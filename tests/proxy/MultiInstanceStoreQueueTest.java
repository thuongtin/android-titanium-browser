// Copyright 2026 The Chromium Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

package org.chromium.chrome.browser.profiles;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayDeque;
import java.util.Map;
import java.util.Queue;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Verifies the profile-scoped queued write/reload/delete protocol mirrored in
 * MultiInstancePersistentStore (patches/0002, Codex R5 #3): destination AtomicFile and snapshot are
 * captured synchronously before enqueueing onto the SequencedTaskRunner so profile switches cannot
 * redirect queued writes into another profile's proto file.
 */
public final class MultiInstanceStoreQueueTest {
    private static int sPassed;

    private static void check(boolean cond, String msg) {
        if (!cond) throw new AssertionError("FAIL: " + msg);
        sPassed++;
    }

    private static void checkEq(Object expected, Object actual, String msg) {
        if ((expected == null && actual != null)
                || (expected != null && !expected.equals(actual))) {
            throw new AssertionError(
                    "FAIL: " + msg + " expected=" + expected + " actual=" + actual);
        }
        sPassed++;
    }

    /** Deferred single-threaded sequenced queue simulating Chromium's SequencedTaskRunner. */
    private static final class DeferredQueue {
        private final Queue<Runnable> mTasks = new ArrayDeque<>();

        void execute(Runnable r) {
            mTasks.add(r);
        }

        void drainAll() {
            while (!mTasks.isEmpty()) {
                mTasks.poll().run();
            }
        }
    }

    /** Mirrors the exact capture-before-enqueue state machine of MultiInstancePersistentStore. */
    private static final class ProfileProtoStore {
        private final Path mDir;
        private final DeferredQueue mQueue;
        private final Map<String, String> mLatestBySubdir = new ConcurrentHashMap<>();
        private String mActivePrefDir = "Default";
        private String mLoadedSubdir;
        private String mData;

        ProfileProtoStore(Path dir, DeferredQueue queue) {
            mDir = dir;
            mQueue = queue;
            ensureInitialized();
        }

        private static String sanitize(String dirName) {
            if (dirName == null || dirName.isEmpty() || "Default".equals(dirName)) return "";
            StringBuilder sb = new StringBuilder();
            for (int i = 0; i < dirName.length(); i++) {
                char c = dirName.charAt(i);
                if ((c >= 'a' && c <= 'z')
                        || (c >= 'A' && c <= 'Z')
                        || (c >= '0' && c <= '9')
                        || c == '_'
                        || c == '-') {
                    sb.append(c);
                } else {
                    sb.append('_');
                }
            }
            return sb.toString();
        }

        private Path fileForSubdir(String subdir) {
            String name =
                    subdir.isEmpty()
                            ? "multi_instance_data.pb"
                            : "multi_instance_data_" + subdir + ".pb";
            return mDir.resolve(name);
        }

        void setActiveProfile(String dirName) {
            mActivePrefDir = dirName;
            reloadForProfileChange();
        }

        void reloadForProfileChange() {
            mData = null;
            mLoadedSubdir = null;
            ensureInitialized();
        }

        void ensureInitialized() {
            String activeSubdir = sanitize(mActivePrefDir);
            if (mData != null && activeSubdir.equals(mLoadedSubdir)) return;
            mLoadedSubdir = activeSubdir;
            String latest = mLatestBySubdir.get(activeSubdir);
            if (latest != null) {
                mData = latest;
                return;
            }
            Path f = fileForSubdir(activeSubdir);
            if (!Files.exists(f)) {
                mData = "";
            } else {
                try {
                    mData = Files.readString(f, StandardCharsets.UTF_8);
                } catch (IOException e) {
                    mData = "";
                }
            }
        }

        void writeAndSave(String payload) {
            ensureInitialized();
            mData = payload;
            final String data = mData;
            final String targetSubdir =
                    mLoadedSubdir != null ? mLoadedSubdir : sanitize(mActivePrefDir);
            final Path targetFile = fileForSubdir(targetSubdir);
            mLatestBySubdir.put(targetSubdir, data);
            mQueue.execute(
                    () -> {
                        try {
                            Files.writeString(targetFile, data, StandardCharsets.UTF_8);
                        } catch (IOException e) {
                            throw new RuntimeException(e);
                        }
                    });
        }

        void deleteProfileStore(String dirName) {
            String subdir = sanitize(dirName);
            if (subdir.isEmpty()) return;
            mLatestBySubdir.remove(subdir);
            final Path targetFile = fileForSubdir(subdir);
            mQueue.execute(
                    () -> {
                        try {
                            Files.deleteIfExists(targetFile);
                        } catch (IOException e) {
                            throw new RuntimeException(e);
                        }
                    });
        }

        String readCurrent() {
            ensureInitialized();
            return mData;
        }
    }

    public static void main(String[] args) throws Exception {
        Path tmpDir = Files.createTempDirectory("multi_instance_queue_test");
        try {
            DeferredQueue queue = new DeferredQueue();
            ProfileProtoStore store = new ProfileProtoStore(tmpDir, queue);

            // 1. Seed Profile B on disk first so we can prove queued write from A never clobbers B.
            store.setActiveProfile("Profile 2");
            store.writeAndSave("DATA_PROFILE_B");
            queue.drainAll();

            // 2. Switch to Profile A, enqueue saveProto(DATA_PROFILE_A) WITHOUT draining queue,
            //    immediately switch to Profile B (reloadForProfileChange), then drain queue!
            store.setActiveProfile("Profile 1");
            store.writeAndSave("DATA_PROFILE_A");
            store.setActiveProfile("Profile 2");
            checkEq("DATA_PROFILE_B", store.readCurrent(), "Profile B reads its own data immediately");
            queue.drainAll();

            Path fileA = tmpDir.resolve("multi_instance_data_Profile_1.pb");
            Path fileB = tmpDir.resolve("multi_instance_data_Profile_2.pb");
            check(Files.exists(fileA), "Profile A file created on drain");
            check(Files.exists(fileB), "Profile B file still exists");
            checkEq(
                    "DATA_PROFILE_A",
                    Files.readString(fileA, StandardCharsets.UTF_8),
                    "Queued save from A landed strictly in A's file");
            checkEq(
                    "DATA_PROFILE_B",
                    Files.readString(fileB, StandardCharsets.UTF_8),
                    "Profile B file untouched by A's queued write");

            // 3. Switch A -> enqueue save -> switch B -> switch back to A BEFORE queue drains:
            //    in-memory latest snapshot prevents stale disk read.
            store.setActiveProfile("Profile 1");
            store.writeAndSave("DATA_PROFILE_A_V2");
            store.setActiveProfile("Profile 2");
            store.setActiveProfile("Profile 1");
            checkEq(
                    "DATA_PROFILE_A_V2",
                    store.readCurrent(),
                    "Switch back to A before flush sees latest snapshot");

            // 4. Delete Profile A while its saveProto is STILL queued -> sequenced delete runs
            //    strictly AFTER queued save so A's file is NOT recreated after delete.
            store.setActiveProfile("Profile 2");
            store.deleteProfileStore("Profile 1");
            queue.drainAll();
            check(!Files.exists(fileA), "Queued delete removes A's file after queued save");
            checkEq(
                    "DATA_PROFILE_B",
                    Files.readString(fileB, StandardCharsets.UTF_8),
                    "Deleting A leaves B intact");

            System.out.println("ALL_MULTI_INSTANCE_QUEUE_TESTS_PASSED (" + sPassed + " assertions)");
        } finally {
            Files.walk(tmpDir)
                    .sorted((a, b) -> b.compareTo(a))
                    .forEach(p -> p.toFile().delete());
        }
    }
}
