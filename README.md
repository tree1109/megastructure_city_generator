# 巨構都市生成器

[English](README.en.md) · [授權](#授權) · [操作](#操作) · [程式怎麼看](#程式怎麼看) · [測試](#測試)

> **這是一個 fun project，基本上完全是 vibe coding 的產物。**
> 使用的模型：GPT 6.3 Astra 和 Claude Opus 5.6。這份說明也是 AI 寫的。

用一個種子生成整座環世界，和世界上一座座高達數公里、多層樓板疊起來的巨構都市。附一個可以從整個環一路放大到街道上的世界檢視器。用 Godot 4.8 和 GDScript 寫成，不需要外掛。

![從塌落的樓板照進來的日光](docs/images/breach.jpg)

生成的內容只由種子和座標決定。同一個版本裡，同樣的種子到同樣的地方，看到的會是同一條街。

- **環世界**　地形、海岸、氣候、晝夜與遮光陣列、雲、霧、雷雨和風。
- **都市**　核心柱、樓板、承重樑柱、都市分區、街道、建築和可以走進去的室內。
- **歷史**　同一座城市可以切換「演化前」和「演化後」，看坍塌、斷口、滲漏、風化和植被。
- **交通**　高速公路、高鐵、磁浮貨運幹線、區域地鐵、城區高架、連橋、交通塔和升降梯。列車照班次行駛。
- **其他**　老街、公園、水系、汙水處理、輸電網路、舊國界和地名。

## 開始

1. 安裝 [Godot 4.8](https://godotengine.org/download)（標準版即可）。
2. 用 Godot 匯入這個資料夾的 `project.godot`。第一次開啟會先匯入素材。
3. 按 F5。

**記憶體需求較高，執行時會用到近 7 GB 的系統記憶體。** 建議電腦有 16 GB 以上。

畫面使用 Forward+，需要支援 Vulkan、Direct3D 12 或 Metal 的顯示卡。跑不順時，在右側把畫質調成「低」。生成工作主要靠 CPU，第一次進入一座城市要等一下。

想先看看，直接按右側「直接進入實景」底下的地點。

指定種子：

```
godot --path . -- --world-seed=61223
```

## 操作

檢視器有四層，滾輪放大往下一層，`Esc` 回上一層。

| 層 | 看什麼 | 怎麼操作 |
| --- | --- | --- |
| 環世界總覽 | 整個環、遮光陣列和日照 | 點選外環再向上滾動，或輸入 X、Z 公里後按「進入地形」。右拖旋轉。時間用下方的按鈕暫停 |
| 環帶地形 | 地形、都市分布、公路、鐵路、電網、國界 | 單擊定位，WASD 或左拖平移，滾輪放大。左側切換圖層和種子 |
| 都市與巨構 | 一個 4,096 m 分區的完整結構 | 點選樓板，`Q`、`E` 換層。可看剖面、分區、建築群、路線和演化前後。選好後按「進入實景」 |
| 實景 | 實際的街道 | 見下表 |

| 實景按鍵 | 作用 |
| --- | --- |
| `W` `A` `S` `D` | 移動 |
| `Shift` | 加速 |
| `Q` / `E` | 飛行時下降 / 上升 |
| 右鍵拖曳、滾輪 | 飛行時環視、調整速度 |
| `Tab` | 切換飛行和步行。步行時移動滑鼠環視，空白鍵跳躍 |
| `E` 或左鍵 | 步行時使用眼前的升降梯和開關 |
| `F` | 補光，看清楚照不到太陽的樓層 |
| `L` | 顯示或隱藏區塊載入圖 |
| `R` | 回選點 |

一直往上飛會離開城市，看到整個環和遮光板。

![從巨構邊緣看平原和海](docs/images/edge.jpg)

## 程式怎麼看

| 路徑 | 內容 |
| --- | --- |
| [scripts/world/ring/](scripts/world/ring/) | 生成規則。大多只算資料，不碰畫面 |
| [scripts/world/view/](scripts/world/view/) | 把資料變成網格、碰撞和串流 |
| [scripts/world/climate/](scripts/world/climate/) | 時間、日照、天氣、雲、霧和風 |
| [scripts/viewer/](scripts/viewer/) | 檢視器：總覽、[地形](scripts/viewer/atlas/)、[巨構和實景](scripts/viewer/structure/) |
| [scripts/assets/](scripts/assets/) | 家具、街道物件和建築款式，以及抽選權重 |
| [shaders/](shaders/) | 材質、天空、雲和水 |

想改生成結果，可以從這些檔案開始：

- [ring_world.gd](scripts/world/ring/ring_world.gd)：地形和氣候取樣，座標用整數公尺。
- [urban_region.gd](scripts/world/ring/urban_region.gd)：都市群落在哪裡、規模多大。
- [structure_volume.gd](scripts/world/ring/structure_volume.gd)：核心柱和樓板，每格 256 m。
- [city_blocks.gd](scripts/world/ring/city_blocks.gd)：街廓裡的建築。
- [street_weave.gd](scripts/world/ring/street_weave.gd)：老街。
- [site_history.gd](scripts/world/ring/site_history.gd)：城市怎麼老化和坍塌。
- [asset_pools.gd](scripts/assets/asset_pools.gd)：各種素材出現的機率。
- [ring_stream.gd](scripts/world/view/ring_stream.gd)：實景的區塊載入和浮動原點。

要加一個「直接進入實景」的地點，在 [spots.gd](scripts/viewer/spots.gd) 加一行。

## 測試

```
godot --headless --fixed-fps 60 --path . --script res://tests/journey.gd
```

這支測試會走完四個地點：進入實景、飛行、落地、步行，再逐層返回。後面加 `-- 0` 只跑第一個。[tests/world/](tests/world/) 是各項生成規則的測試，每支都可以用同樣的方式單獨執行。`roof_filter.gd` 和 `cloud_frames.gd` 要用到顯示卡，執行時拿掉 `--headless`。

第一次執行測試前，先跑一次 `godot --headless --import`。

## 授權

程式、模型和聲音都以 [MIT](LICENSE) 授權。Copyright © 2026 tree1109。

- 列車模型用 Blender 製作，聲音由程式合成，都是為這個專案做的。
- 沒有附字型檔，介面使用系統裡的中文字型。貨運列車車身的字取自 Noto Sans TC，見[第三方素材](THIRD_PARTY.md)。
- [Godot Engine](https://godotengine.org/license) 以 MIT 授權，不包含在這裡。匯出成執行檔發行時，要附上 Godot 的授權文字。
