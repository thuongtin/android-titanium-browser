# Nguồn danh mục thiết bị

Danh mục trong `BrowserProfileDeviceCatalog.java` có 176 máy. Mỗi máy được lấy từ hai nơi
của dự án LineageOS và ghi lại commit để tra lại:

- [lineage_wiki](https://github.com/LineageOS/lineage_wiki/tree/6205c713accb/_data/devices), commit `6205c713accb`: tên, mã máy,
  GPU, số nhân, RAM và độ phân giải.
- Device tree của từng máy (cột cuối, dạng `repo@commit` trong tổ chức LineageOS): mật độ màn hình
  (`TARGET_SCREEN_DENSITY`), Android lúc bán ra (`SHIPPING_API_LEVEL`) và bản Android của firmware chính hãng
  (`BuildFingerprint`). Vài giá trị nằm trong cây dùng chung được khai báo ở `lineage.dependencies`.

Quy tắc lọc:

- Bỏ máy thiếu dữ liệu, có nhiều giá trị mâu thuẫn, hoặc khoảng Android bị ngược.
- Bỏ máy có GPU Xclipse, PowerVR vì chưa có nguồn cho chuỗi WebGL. Bỏ Galaxy S23 vì mật độ trong device tree
  (450) khác mẫu đang có (480).
- Bỏ máy có chiều ngang CSS ngoài 340 đến 480. Một mã máy chỉ thuộc một thiết bị.
- RAM là giá trị web đọc được. Chromium trên Android làm tròn theo luỹ thừa của 2 và chặn ở 8, nên 6 GB
  thành 4, còn 12 hoặc 16 GB thành 8. Bản 2 và 3 GB bị bỏ.

Mật độ là của bản LineageOS, có thể khác mặc định của hãng. Người dùng Android cũng đổi được mục Cỡ hiển thị,
nên các mức mật độ khác được tính theo công thức `DisplayDensityUtils` của AOSP. Chưa đối chiếu trên máy thật.

| Máy | GPU | Nhân | RAM | Màn hình | Mật độ | Android | Device tree |
|---|---|---|---|---|---|---|---|
| Pixel 4a | Adreno (TM) 618 | 8 | 4 | 1080×2340 | 440 | 10 đến 13 | google_sunfish@264006f59211 |
| Pixel 4a 5G | Adreno (TM) 620 | 8 | 4 | 1080×2340 | 420 | 11 đến 14 | google_bramble@1150c87dd546 |
| Pixel 5 | Adreno (TM) 620 | 8 | 8 | 1080×2340 | 440 | 11 đến 14 | google_redfin@17d0f5eb70e9 |
| Pixel 5a | Adreno (TM) 620 | 8 | 4 | 1080×2400 | 420 | 11 đến 14 | google_barbet@24101a383bb1 |
| Pixel 6 | Mali-G78 | 8 | 8 | 1080×2400 | 420 | 12 đến 17 | google_oriole@bec55ea9da93 |
| Pixel 6 Pro | Mali-G78 | 8 | 8 | 1440×3120 | 560 | 12 đến 17 | google_raven@01f7e053fec6 |
| Pixel 6a | Mali-G78 | 8 | 4 | 1080×2400 | 420 | 12 đến 17 | google_bluejay@d0499ef8f5b2 |
| Pixel 7 | Mali-G710 | 8 | 8 | 1080×2400 | 420 | 13 đến 17 | google_panther@3b203df95761 |
| Pixel 7 Pro | Mali-G710 | 8 | 8 | 1440×3120 | 560 | 13 đến 17 | google_cheetah@f7be1471e3e4 |
| Pixel 7a | Mali-G710 | 8 | 8 | 1080×2400 | 420 | 13 đến 17 | google_lynx@863e4b8ca9e1 |
| Pixel 8 | Mali-G715 | 9 | 8 | 1080×2400 | 420 | 14 đến 17 | google_shiba@fafdeb97d358 |
| Pixel 8 Pro | Mali-G715 | 9 | 8 | 1344×2992 | 480 | 14 đến 17 | google_husky@58fde14a7aeb |
| Pixel 8a | Mali-G715 | 9 | 8 | 1080×2400 | 420 | 14 đến 17 | google_akita@26fc16b9880a |
| Pixel 9 | Mali-G715 | 8 | 8 | 1080×2424 | 420 | 14 đến 17 | google_tokay@410632c0d815 |
| Pixel 9 Pro | Mali-G715 | 8 | 8 | 1280×2856 | 480 | 14 đến 17 | google_caiman@bd1630783095 |
| Pixel 9 Pro XL | Mali-G715 | 8 | 8 | 1344×2992 | 480 | 14 đến 17 | google_komodo@b649cd680760 |
| Pixel 9a | Mali-G715 | 8 | 8 | 1080×2424 | 420 | 15 đến 17 | google_tegu@0ab6b5efe96e |
| Pixel 10a | Mali-G715 | 8 | 8 | 1080×2424 | 420 | 15 đến 17 | google_stallion@db6df9f7105c |
| Galaxy A52 4G | Adreno (TM) 618 | 8 | 4/8 | 1080×2400 | 420 | 11 đến 11 | samsung_a52q@20cb367e233a |
| Galaxy A52s 5G | Adreno (TM) 642L | 8 | 4/8 | 1080×2400 | 450 | 11 đến 11 | samsung_a52sxq@a0d208f69ac1 |
| Galaxy A71 | Adreno (TM) 618 | 8 | 4/8 | 1080×2400 | 420 | 10 đến 13 | samsung_a71@db7cbe04a988 |
| Galaxy A72 | Adreno (TM) 618 | 8 | 4/8 | 1080×2400 | 450 | 11 đến 11 | samsung_a72q@4a717cc1b8ff |
| Galaxy M52 5G | Adreno (TM) 642L | 8 | 4/8 | 1080×2400 | 420 | 11 đến 11 | samsung_m52xq@c255cf9ed1c1 |
| Galaxy Note20 | Mali-G77 | 8 | 8 | 1080×2400 | 450 | 10 đến 11 | samsung_c1s@750318b42494 |
| Galaxy Note20 Ultra | Mali-G77 | 8 | 8 | 1440×3088 | 560 | 10 đến 11 | samsung_c2s@af28f414ac18 |
| Galaxy S20 | Mali-G77 | 8 | 8 | 1440×3200 | 640 | 10 đến 11 | samsung_x1s@0444995ca237 |
| Galaxy S20 FE | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 420 | 10 đến 11 | samsung_r8q@7ef03ed1197a |
| Galaxy S20 FE 5G | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 420 | 10 đến 11 | samsung_r8q@7ef03ed1197a |
| Galaxy S20 FE (Exynos) | Mali-G77 | 8 | 4/8 | 1080×2400 | 420 | 10 đến 11 | samsung_r8s@1dcaf8f41ff1 |
| Galaxy S20 Ultra | Mali-G77 | 8 | 8 | 1440×3200 | 560 | 10 đến 11 | samsung_z3s@94abd47d5e78 |
| Galaxy S20+ | Mali-G77 | 8 | 8 | 1440×3200 | 600 | 10 đến 11 | samsung_y2s@0e84dc503257 |
| Mi 10 | Adreno (TM) 650 | 8 | 8 | 1080×2340 | 440 | 10 đến 13 | xiaomi_umi@8e115b1ed63c |
| Mi 10 Lite 5G | Adreno (TM) 620 | 8 | 4/8 | 1080×2340 | 440 | 10 đến 12 | xiaomi_monet@60bd6fc4cc9b |
| Mi 10 Pro | Adreno (TM) 650 | 8 | 8 | 1080×2340 | 440 | 10 đến 13 | xiaomi_cmi@7f75e59ee890 |
| Mi 10 Ultra | Adreno (TM) 650 | 8 | 8 | 1080×2340 | 440 | 10 đến 13 | xiaomi_cas@37603f66c884 |
| Mi 10i 5G | Adreno (TM) 619 | 8 | 4/8 | 1080×2400 | 440 | 10 đến 12 | xiaomi_gauguin@40eb9c59a99c |
| Mi 10S | Adreno (TM) 650 | 8 | 8 | 1080×2340 | 440 | 11 đến 13 | xiaomi_thyme@896b8ce204e1 |
| Mi 10T | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 440 | 10 đến 12 | xiaomi_apollon@db85210a0ec7 |
| Mi 10T Lite 5G | Adreno (TM) 619 | 8 | 4 | 1080×2400 | 440 | 10 đến 12 | xiaomi_gauguin@40eb9c59a99c |
| Mi 10T Pro | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 440 | 10 đến 12 | xiaomi_apollon@db85210a0ec7 |
| Mi 11 | Adreno (TM) 660 | 8 | 4/8 | 1440×3200 | 560 | 11 đến 14 | xiaomi_venus@de881b6a9800 |
| Mi 11 Pro | Adreno (TM) 660 | 8 | 8 | 1440×3200 | 560 | 11 đến 14 | xiaomi_mars@0fbf3ca76034 |
| Mi 11X | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 440 | 11 đến 13 | xiaomi_alioth@ed5194c1ff26 |
| Xiaomi 12 | Adreno (TM) 730 | 8 | 8 | 1080×2400 | 440 | 12 đến 15 | xiaomi_cupid@0a5ccf9a88df |
| Xiaomi 12 Pro | Adreno (TM) 730 | 8 | 8 | 1440×3200 | 560 | 12 đến 15 | xiaomi_zeus@d8565b3a05fc |
| Xiaomi 12S | Adreno (TM) 730 | 8 | 8 | 1080×2400 | 440 | 12 đến 15 | xiaomi_mayfly@3a18f79261d3 |
| Xiaomi 12S Pro | Adreno (TM) 730 | 8 | 8 | 1440×3200 | 560 | 12 đến 15 | xiaomi_unicorn@9fc2be64dfe9 |
| Xiaomi 12S Ultra | Adreno (TM) 730 | 8 | 8 | 1440×3200 | 560 | 12 đến 15 | xiaomi_thor@eee4dc01351d |
| Xiaomi 12T | Mali-G610 | 8 | 8 | 1220×2712 | 440 | 12 đến 15 | xiaomi_plato@0c48b75e41a1 |
| Xiaomi 12T Pro | Adreno (TM) 730 | 8 | 8 | 1220×2712 | 480 | 12 đến 15 | xiaomi_diting@6f61db710e20 |
| Xiaomi 13 | Adreno (TM) 740 | 8 | 8 | 1080×2400 | 420 | 13 đến 16 | xiaomi_fuxi@0d59a57f1ccc |
| Xiaomi 13 Pro | Adreno (TM) 740 | 8 | 8 | 1440×3200 | 560 | 13 đến 16 | xiaomi_nuwa@2b959d9f9e17 |
| Redmi K30 Pro | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 440 | 10 đến 12 | xiaomi_lmi@1f0372de77c5 |
| Redmi K30 Pro Zoom Edition | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 440 | 10 đến 12 | xiaomi_lmi@1f0372de77c5 |
| Redmi K30S Ultra | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 440 | 10 đến 12 | xiaomi_apollon@db85210a0ec7 |
| Redmi K40 | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 440 | 11 đến 13 | xiaomi_alioth@ed5194c1ff26 |
| Redmi K40S | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 440 | 12 đến 13 | xiaomi_munch@5106fab34a20 |
| Redmi K50 Ultra | Adreno (TM) 730 | 8 | 8 | 1220×2712 | 480 | 12 đến 15 | xiaomi_diting@6f61db710e20 |
| Redmi K50i | Mali-G610 | 8 | 4/8 | 1080×2460 | 420 | 12 đến 14 | xiaomi_xaga@6a08306b6d00 |
| Redmi K60 | Adreno (TM) 730 | 8 | 8 | 1440×3200 | 560 | 12 đến 15 | xiaomi_mondrian@df04854290d5 |
| Redmi K60 Pro | Adreno (TM) 740 | 8 | 8 | 1440×3200 | 540 | 13 đến 16 | xiaomi_socrates@769b1ff48642 |
| Redmi K70 | Adreno (TM) 740 | 8 | 8 | 1440×3200 | 530 | 13 đến 16 | xiaomi_vermeer@18e9c282c29f |
| Redmi K70E | Mali-G615 | 8 | 8 | 1220×2712 | 480 | 14 đến 16 | xiaomi_duchamp@22fa49925bc7 |
| Redmi Note 9 Pro | Adreno (TM) 618 | 8 | 4/8 | 1080×2400 | 440 | 10 đến 12 | xiaomi_miatoll@37aff784f7c7 |
| Redmi Note 9 Pro 5G | Adreno (TM) 619 | 8 | 4/8 | 1080×2400 | 440 | 10 đến 12 | xiaomi_gauguin@40eb9c59a99c |
| Redmi Note 9 Pro Max | Adreno (TM) 618 | 8 | 4/8 | 1080×2400 | 440 | 10 đến 12 | xiaomi_miatoll@37aff784f7c7 |
| Redmi Note 9S | Adreno (TM) 618 | 8 | 4 | 1080×2400 | 440 | 10 đến 12 | xiaomi_miatoll@37aff784f7c7 |
| Redmi Note 10 Lite | Adreno (TM) 618 | 8 | 4 | 1080×2400 | 440 | 10 đến 12 | xiaomi_miatoll@37aff784f7c7 |
| Redmi Note 10 Pro | Adreno (TM) 618 | 8 | 4/8 | 1080×2400 | 440 | 11 đến 13 | xiaomi_sweet@894ae0bb9465 |
| Redmi Note 11T Pro | Mali-G610 | 8 | 4/8 | 1080×2460 | 420 | 12 đến 14 | xiaomi_xaga@6a08306b6d00 |
| Redmi Note 11T Pro+ | Mali-G610 | 8 | 8 | 1080×2460 | 420 | 12 đến 14 | xiaomi_xaga@6a08306b6d00 |
| Redmi Note 12 Turbo | Adreno (TM) 725 | 8 | 8 | 1080×2400 | 440 | 12 đến 15 | xiaomi_marble@bc25a00fcc27 |
| Redmi Note 13 Pro 5G | Adreno (TM) 710 | 8 | 8 | 1220×2712 | 480 | 12 đến 16 | xiaomi_garnet@0675e86a5edd |
| Redmi Turbo 3 | Adreno (TM) 735 | 8 | 8 | 1220×2712 | 480 | 14 đến 16 | xiaomi_peridot@93c8e9709ace |
| POCO F2 Pro | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 440 | 10 đến 12 | xiaomi_lmi@1f0372de77c5 |
| POCO F3 | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 440 | 11 đến 13 | xiaomi_alioth@ed5194c1ff26 |
| POCO F4 | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 440 | 12 đến 13 | xiaomi_munch@5106fab34a20 |
| POCO F5 | Adreno (TM) 725 | 8 | 8 | 1080×2400 | 440 | 12 đến 15 | xiaomi_marble@bc25a00fcc27 |
| POCO F5 Pro | Adreno (TM) 730 | 8 | 8 | 1440×3200 | 560 | 12 đến 15 | xiaomi_mondrian@df04854290d5 |
| POCO F6 | Adreno (TM) 735 | 8 | 8 | 1220×2712 | 480 | 14 đến 16 | xiaomi_peridot@93c8e9709ace |
| POCO F6 Pro | Adreno (TM) 740 | 8 | 8 | 1440×3200 | 530 | 13 đến 16 | xiaomi_vermeer@18e9c282c29f |
| POCO M2 Pro | Adreno (TM) 618 | 8 | 4 | 1080×2400 | 440 | 10 đến 12 | xiaomi_miatoll@37aff784f7c7 |
| POCO X3 NFC | Adreno (TM) 618 | 8 | 4/8 | 1080×2400 | 440 | 10 đến 12 | xiaomi_surya@e5a8a8a42c95 |
| POCO X3 Pro | Adreno (TM) 640 | 8 | 4/8 | 1080×2400 | 440 | 11 đến 13 | xiaomi_vayu@e256c4357162 |
| POCO X4 GT | Mali-G610 | 8 | 8 | 1080×2460 | 420 | 12 đến 14 | xiaomi_xaga@6a08306b6d00 |
| POCO X6 5G | Adreno (TM) 710 | 8 | 8 | 1220×2712 | 480 | 12 đến 16 | xiaomi_garnet@0675e86a5edd |
| POCO X6 Pro | Mali-G615 | 8 | 8 | 1220×2712 | 480 | 14 đến 16 | xiaomi_duchamp@22fa49925bc7 |
| OnePlus 8 | Adreno (TM) 650 | 8 | 8 | 1080×2400 | 450 | 10 đến 13 | oneplus_instantnoodle@674e9026b741 |
| OnePlus 8T | Adreno (TM) 650 | 8 | 8 | 1080×2400 | 450 | 11 đến 14 | oneplus_kebab@84a487add97b |
| OnePlus 9 | Adreno (TM) 660 | 8 | 8 | 1080×2400 | 450 | 11 đến 14 | oneplus_lemonade@5fc83c86c00c |
| OnePlus 9R | Adreno (TM) 650 | 8 | 8 | 1080×2400 | 450 | 11 đến 14 | oneplus_lemonades@60db028cf34f |
| OnePlus 9RT | Adreno (TM) 660 | 8 | 8 | 1080×2400 | 450 | 11 đến 14 | oneplus_martini@3c226659a17d |
| OnePlus 12 | Adreno (TM) 750 | 8 | 8 | 1440×3216 | 640 | 14 đến 16 | oneplus_waffle@0b070287e5cc |
| OnePlus 13 | Adreno (TM) 830 | 8 | 8 | 1440×3168 | 640 | 15 đến 16 | oneplus_dodge@0e422e2f4393 |
| OnePlus 13R | Adreno (TM) 750 | 8 | 8 | 1264×2780 | 560 | 15 đến 16 | oneplus_giulia@7d97e3507990 |
| OnePlus 15 | Adreno (TM) 840 | 8 | 8 | 1272×2772 | 560 | 16 đến 17 | oneplus_infiniti@17e40e7373fa |
| OnePlus 15T | Adreno (TM) 840 | 8 | 8 | 1216×2640 | 560 | 16 đến 17 | oneplus_fairlady@a01872a9389f |
| OnePlus Ace 3 Pro | Adreno (TM) 750 | 8 | 8 | 1264×2780 | 560 | 14 đến 16 | oneplus_corvette@95c0c20f713e |
| OnePlus Ace 3V | Adreno (TM) 732 | 8 | 8 | 1240×2772 | 530 | 14 đến 16 | oneplus_audi@79b01db69a59 |
| OnePlus Ace 5 | Adreno (TM) 750 | 8 | 8 | 1264×2780 | 560 | 15 đến 16 | oneplus_giuliac@1a32747d614e |
| OnePlus Ace 5 Pro | Adreno (TM) 830 | 8 | 8 | 1264×2780 | 560 | 15 đến 16 | oneplus_hummer@f51764c810b8 |
| OnePlus Ace 6 | Adreno (TM) 830 | 8 | 8 | 1272×2800 | 560 | 15 đến 16 | oneplus_ktm@1d388ced935b |
| OnePlus Nord | Adreno (TM) 620 | 8 | 4/8 | 1080×2400 | 440 | 10 đến 12 | oneplus_avicii@0ec2775a3851 |
| OnePlus Nord 4 | Adreno (TM) 732 | 8 | 8 | 1240×2772 | 560 | 14 đến 16 | oneplus_avalon@71b43a656e53 |
| OnePlus Nord 5 | Adreno (TM) 735 | 8 | 8 | 1272×2800 | 560 | 15 đến 16 | oneplus_lexus@df80ef6e3f17 |
| OnePlus Nord CE4 | Adreno (TM) 720 | 8 | 8 | 1080×2412 | 450 | 13 đến 16 | oneplus_benz@5a831a87e8a1 |
| OnePlus Nord CE 2 Lite 5G | Adreno (TM) 619 | 8 | 4/8 | 1080×2412 | 450 | 12 đến 14 | oneplus_oscaro@72187cc66407 |
| OnePlus Nord CE 3 Lite 5G | Adreno (TM) 619 | 8 | 8 | 1080×2400 | 450 | 12 đến 15 | oneplus_larry@c61f542b529d |
| OnePlus Nord CE 5G | Adreno (TM) 619 | 8 | 4/8 | 1080×2400 | 450 | 10 đến 13 | oneplus_ebba@e5d5bd403fa0 |
| OnePlus Nord N10 | Adreno (TM) 619L | 8 | 4 | 1080×2400 | 440 | 10 đến 11 | oneplus_billie@278b13909415 |
| OnePlus Nord N20 | Adreno (TM) 619 | 8 | 4 | 1080×2400 | 450 | 12 đến 12 | oneplus_gunnar@b8d136148691 |
| OnePlus Nord N30 5G | Adreno (TM) 619 | 8 | 8 | 1080×2400 | 450 | 12 đến 15 | oneplus_larry@c61f542b529d |
| OnePlus Nord N200 | Adreno (TM) 619 | 8 | 4 | 1080×2400 | 450 | 11 đến 12 | oneplus_dre@406559edd2c5 |
| moto e7 plus | Adreno (TM) 610 | 8 | 4 | 720×1600 | 280 | 10 đến 10 | motorola_guam@9a0e90df7680 |
| moto g8 | Adreno (TM) 610 | 8 | 4 | 720×1560 | 320 | 10 đến 11 | motorola_rav@43c404f2b451 |
| moto g9 play | Adreno (TM) 610 | 8 | 4 | 720×1600 | 280 | 10 đến 11 | motorola_guamp@bc44a63fdeb6 |
| moto g9 power | Adreno (TM) 610 | 8 | 4 | 720×1640 | 280 | 10 đến 11 | motorola_cebu@a58c079220af |
| moto g10 | Adreno (TM) 610 | 8 | 4 | 720×1600 | 280 | 11 đến 11 | motorola_capri@a6c1979d4c26 |
| moto g30 | Adreno (TM) 610 | 8 | 4 | 720×1600 | 280 | 11 đến 12 | motorola_caprip@04e0943e2a7a |
| moto g32 | Adreno (TM) 610 | 8 | 4/8 | 1080×2400 | 400 | 12 đến 13 | motorola_devon@c5c55ad76a69 |
| moto g34 5G | Adreno (TM) 619 | 8 | 4/8 | 720×1600 | 280 | 14 đến 15 | motorola_fogos@3cdcea745cdd |
| moto g42 | Adreno (TM) 610 | 8 | 4 | 1080×2400 | 420 | 12 đến 13 | motorola_hawao@d32ee9d9943c |
| moto g50 | Adreno (TM) 619 | 8 | 4 | 720×1600 | 280 | 11 đến 12 | motorola_ibiza@9c3cff612d1c |
| moto g52 | Adreno (TM) 610 | 8 | 4 | 1080×2400 | 400 | 12 đến 13 | motorola_rhode@65706381a40e |
| moto g82 5G | Adreno (TM) 619 | 8 | 4/8 | 1080×2400 | 400 | 12 đến 13 | motorola_rhodep@2888749acd3d |
| moto g84 5G | Adreno (TM) 619 | 8 | 8 | 1080×2400 | 400 | 13 đến 15 | motorola_bangkk@cd86441a5440 |
| moto g200 5G | Adreno (TM) 660 | 8 | 8 | 1080×2460 | 400 | 11 đến 12 | motorola_xpeng@dcd958e13d14 |
| moto g 5G | Adreno (TM) 619 | 8 | 4 | 1080×2400 | 420 | 10 đến 11 | motorola_kiev@7b532f66b84f |
| moto g 5G - 2024 | Adreno (TM) 619 | 8 | 4 | 720×1612 | 280 | 14 đến 15 | motorola_fogo@3612945c8dfe |
| moto g 5G plus | Adreno (TM) 620 | 8 | 4/8 | 1080×2520 | 420 | 10 đến 11 | motorola_nairo@8366885f8cd9 |
| moto g power 2021 | Adreno (TM) 610 | 8 | 4 | 720×1600 | 280 | 10 đến 11 | motorola_borneo@264dbf4e78ce |
| moto g stylus 5G | Adreno (TM) 619 | 8 | 4 | 1080×2400 | 400 | 11 đến 12 | motorola_denver@1bfddf517b6b |
| moto g stylus 5G (2022) | Adreno (TM) 619 | 8 | 4/8 | 1080×2460 | 400 | 12 đến 13 | motorola_milanf@8e680a7ce568 |
| moto g stylus 5G (2023) | Adreno (TM) 710 | 8 | 4 | 1080×2400 | 400 | 13 đến 14 | motorola_genevn@5ebcacf4ab2f |
| motorola defy 2021 | Adreno (TM) 610 | 8 | 4 | 720×1600 | 280 | 10 đến 11 | motorola_bathena@26c84de77d53 |
| motorola edge | Adreno (TM) 620 | 8 | 4 | 1080×2340 | 420 | 10 đến 11 | motorola_racer@06544723a931 |
| motorola edge 20 | Adreno (TM) 642L | 8 | 8 | 1080×2400 | 400 | 11 đến 13 | motorola_berlin@01469d55ae68 |
| motorola edge 20 pro | Adreno (TM) 650 | 8 | 4/8 | 1080×2400 | 400 | 11 đến 13 | motorola_pstar@ef2f1da602df |
| motorola edge 30 | Adreno (TM) 642L | 8 | 4/8 | 1080×2400 | 400 | 12 đến 14 | motorola_dubai@7a80c99ae50c |
| motorola edge 30 fusion | Adreno (TM) 660 | 8 | 8 | 1080×2400 | 400 | 12 đến 14 | motorola_tundra@27ffec4fdbb4 |
| motorola edge 30 neo | Adreno (TM) 619 | 8 | 4/8 | 1080×2400 | 420 | 12 đến 14 | motorola_miami@7f7d3793de5d |
| motorola edge 30 ultra | Adreno (TM) 730 | 8 | 8 | 1080×2400 | 400 | 12 đến 15 | motorola_eqs@f5061b90eb76 |
| motorola edge 40 | Mali-G77 | 8 | 8 | 1080×2400 | 400 | 13 đến 15 | motorola_lyriq@192737ade69f |
| motorola edge 40 neo | Mali-G610 | 8 | 8 | 1080×2400 | 400 | 12 đến 15 | motorola_manaus@0dba6fc39c2d |
| motorola edge 40 pro | Adreno (TM) 740 | 8 | 8 | 1080×2400 | 400 | 13 đến 16 | motorola_rtwo@3117c5634b98 |
| motorola edge 70 | Adreno (TM) 722 | 8 | 8 | 1220×2712 | 480 | 16 đến 16 | motorola_roadstr@0f699850e8a2 |
| motorola edge 2021 | Adreno (TM) 642L | 8 | 8 | 1080×2460 | 400 | 11 đến 13 | motorola_berlna@074f5fe1ad4a |
| motorola edge 2024 | Adreno (TM) 710 | 8 | 8 | 1080×2400 | 400 | 14 đến 16 | motorola_avatrn@3a1601755f01 |
| motorola edge s | Adreno (TM) 650 | 8 | 4/8 | 1080×2520 | 480 | 11 đến 12 | motorola_nio@269cefb2c8f5 |
| ThinkPhone by motorola | Adreno (TM) 730 | 8 | 8 | 1080×2400 | 400 | 13 đến 16 | motorola_bronco@b6974906c7aa |
| realme 9 5G | Adreno (TM) 619 | 8 | 4 | 1080×2412 | 480 | 12 đến 14 | realme_oscarru@e33a0122d2c8 |
| realme 9 Pro 5G | Adreno (TM) 619 | 8 | 4/8 | 1080×2412 | 480 | 12 đến 14 | realme_oscar@b5affdb7e0b1 |
| realme 10 Pro 5G | Adreno (TM) 619 | 8 | 4/8 | 1080×2400 | 480 | 12 đến 14 | realme_luigi@9522522c7364 |
| realme GT7 Pro | Adreno (TM) 830 | 8 | 8 | 1264×2780 | 530 | 15 đến 16 | realme_pista@f90cedc7ae50 |
| realme GT7 Pro Racing Edition | Adreno (TM) 830 | 8 | 8 | 1264×2780 | 530 | 15 đến 16 | realme_piloti@3ab46872bccb |
| realme GT Neo6 | Adreno (TM) 735 | 8 | 8 | 1264×2780 | 560 | 14 đến 16 | realme_bale@18fcd02fb72a |
| realme Q5 | Adreno (TM) 619 | 8 | 4/8 | 1080×2412 | 480 | 12 đến 14 | realme_oscarc@40f6c35b7ee4 |
| Sony Xperia 1 VI | Adreno (TM) 750 | 8 | 8 | 1080×2340 | 420 | 14 đến 16 | sony_pdx245@50382ff4096d |
| Sony Xperia 5 II | Adreno (TM) 650 | 8 | 8 | 1080×2520 | 420 | 10 đến 12 | sony_pdx206@4c1530460ecc |
| Sony Xperia 5 III | Adreno (TM) 660 | 8 | 8 | 1080×2520 | 420 | 11 đến 13 | sony_pdx214@5f1ac3a62e4b |
| Sony Xperia 5 IV | Adreno (TM) 730 | 8 | 8 | 1080×2520 | 420 | 12 đến 14 | sony_pdx224@0887e1f6a7e0 |
| Sony Xperia 5 V | Adreno (TM) 740 | 8 | 8 | 1080×2520 | 420 | 13 đến 15 | sony_pdx237@9be1039b7a3e |
| Sony Xperia 10 IV | Adreno (TM) 619 | 8 | 4 | 1080×2520 | 420 | 12 đến 14 | sony_pdx225@ce7ff0dc993b |
| Sony Xperia 10 V | Adreno (TM) 619 | 8 | 4/8 | 1080×2520 | 420 | 13 đến 15 | sony_pdx235@0559de69466e |
| Sony Xperia 10 VII | Adreno (TM) 710 | 8 | 8 | 1080×2340 | 420 | 15 đến 17 | sony_pdx257@b60e55a53ceb |
| Sony Xperia 10 VIII | Adreno (TM) 710 | 8 | 8 | 1080×2340 | 420 | 16 đến 17 | sony_pdx268@97622c074039 |
| LG V60 ThinQ | Adreno (TM) 650 | 8 | 8 | 1080×2460 | 420 | 10 đến 13 | lge_timelm@8edf676c4bd4 |
| LG Velvet 4G | Adreno (TM) 630 | 8 | 4 | 1080×2460 | 420 | 10 đến 12 | lge_caymanslm@7042451b2035 |
| LG Velvet 5G | Adreno (TM) 620 | 8 | 4/8 | 1080×2460 | 440 | 10 đến 13 | lge_caymanlm@c4e24e8e0b63 |
| LG Wing | Adreno (TM) 620 | 8 | 8 | 1080×2460 | 440 | 10 đến 13 | lge_winglm@49076e5e7392 |
| Fairphone 4 | Adreno (TM) 619 | 8 | 4/8 | 1080×2340 | 440 | 11 đến 15 | fairphone_FP4@3b0a221be9a5 |
| Fairphone 5 | Adreno (TM) 643L | 8 | 8 | 1224×2700 | 480 | 13 đến 15 | fairphone_FP5@a06521760651 |
| Fairphone (Gen. 6) | Adreno (TM) 810 | 8 | 8 | 1116×2484 | 440 | 15 đến 16 | fairphone_FP6@c5ac3459bedf |
| Nothing Phone (1) | Adreno (TM) 642L | 8 | 8 | 1080×2400 | 420 | 12 đến 15 | nothing_Spacewar@02595ffcc113 |
| ASUS ZenFone 8 | Adreno (TM) 660 | 8 | 4/8 | 1080×2400 | 440 | 11 đến 13 | asus_sake@f125771f22ea |
| nubia Red Magic 5G | Adreno (TM) 650 | 8 | 8 | 1080×2340 | 420 | 10 đến 11 | nubia_nx659j@b248698b1315 |
