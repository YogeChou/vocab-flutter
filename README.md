# Vocab — 日文單字卡（Flutter）

用 Flutter 改寫的跨平台日文單字卡 app，對應原本的 SwiftUI / SwiftData 版。

- **iPhone 與 Android 同一套程式碼**
- **漢字上方平假名**（振假名）：手動標記 `食[た]べ物[もの]`，或自動對應「單字 + 讀音」
- **卡片正反面 3D 翻面**：正面日文，背面中文意思 + 例句
- **FSRS-6 排程**（21 參數，與 py-fsrs / 原 Swift 版同一套公式）
- **JSON / CSV 匯入**，欄位別名寬鬆比對，三種重複處理策略
- **難字診斷**、標籤分組、統計圖表、設定與參數匯出

資料存在本機 SQLite（`sqflite`），設定存在 `SharedPreferences`。

---

## 環境需求

| 用途 | 需求 |
|------|------|
| 共通 | [Flutter](https://docs.flutter.dev/get-started/install) **3.24+**（本專案以 3.38 / Dart 3.10 驗證） |
| iPhone | macOS + **Xcode 15+**，**iOS 15.0+**，實體機需 Apple ID（免費即可） |
| Android | **Android Studio**（或僅 command-line tools）+ 模擬器或 USB 除錯實體機 |

確認工具：

```bash
flutter doctor
```

建議 `flutter doctor` 裡 iOS toolchain / Android toolchain 都打勾再繼續。

---

## 取得專案與依賴

```bash
cd <專案資料夾>
flutter pub get
```

---

## 如何 Build

### Debug（開發用）

```bash
# 目前連上的預設裝置
flutter run

# 指定平台
flutter run -d ios
flutter run -d android

# 列出可用裝置
flutter devices
```

### Release（較接近上架效能）

```bash
# iOS（需簽章；見下方「iPhone local testing」）
flutter build ios --release

# Android APK
flutter build apk --release

# Android App Bundle（上架 Google Play 用）
flutter build appbundle --release
```

產物位置：

- iOS：`build/ios/iphoneos/Runner.app`（通常再透過 Xcode / `flutter run --release` 裝到裝置）
- Android APK：`build/app/outputs/flutter-apk/app-release.apk`
- Android AAB：`build/app/outputs/bundle/release/app-release.aab`

### 改 Bundle / Application ID

預設是 `com.example.vocab`。上架或簽章前請改成你自己的：

1. **iOS**：用 Xcode 開啟 `ios/Runner.xcworkspace` → Runner target → **Signing & Capabilities**  
   - Bundle Identifier 例如 `com.yourname.vocab`  
   - Team 選你的 Apple ID
2. **Android**：編輯 `android/app/build.gradle.kts` 裡的 `applicationId`（以及 `namespace` 若需要）

桌面顯示名稱是「日本語本当上手」（`ios/Runner/Info.plist` 的 `CFBundleDisplayName`、`android/.../AndroidManifest.xml` 的 `android:label`）。

---

## iPhone 上做 Local Testing

### A. 模擬器

```bash
open -a Simulator
flutter devices          # 應看到 iPhone 模擬器
flutter run -d ios
```

或：

```bash
flutter run -d "iPhone 16"
```

### B. 實體 iPhone

1. 用線接上 iPhone，解鎖，若跳出「信任此電腦」請信任。
2. iOS：**設定 → 隱私權與安全性 → 開發人員模式**（若有）開啟。
3. 第一次建議用 Xcode 確認簽章：

   ```bash
   open ios/Runner.xcworkspace
   ```

   選 **Runner** target → **Signing & Capabilities** → 勾選 Automatically manage signing → 選 Team → Bundle ID 改成唯一值。
4. 回到專案根目錄：

   ```bash
   flutter run -d <你的 iPhone 名稱或 device id>
   ```

   device id 可用 `flutter devices` 查看。

5. 若 iPhone 提示「不受信任的開發者」：  
   **設定 → 一般 → VPN 與裝置管理** → 信任該開發者憑證。

> **免費 Apple ID**：簽出的 app 約 **7 天**過期，再執行一次 `flutter run`（或 Xcode ⌘R）即可，本機 SQLite 資料通常仍在。

### 第一次使用

1. 開啟 app →「單字庫」→ 右上角匯入（或空狀態按鈕）
2. 選 **載入內建範例單字**，會匯入 `assets/sample_vocab.json`（約 20 張）
3. 回到「學習」分頁開始複習

---

## Android 上做 Local Testing

### A. 模擬器

1. 開啟 Android Studio → **Device Manager** → 建立並啟動一台 AVD（建議 API 33+）。
2. 確認裝置出現：

   ```bash
   flutter devices
   flutter run -d android
   ```

### B. 實體 Android 手機

1. 手機開啟 **開發人員選項** 與 **USB 偵錯**。
2. 用 USB 連接電腦，允許這台電腦偵錯。
3. 確認：

   ```bash
   adb devices
   flutter devices
   flutter run -d android
   ```

### 只裝 APK（不經過 `flutter run`）

```bash
flutter build apk --debug          # 或 --release
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

---

## 常用指令摘要

| 目的 | 指令 |
|------|------|
| 裝依賴 | `flutter pub get` |
| 看裝置 | `flutter devices` |
| 跑 iOS | `flutter run -d ios` |
| 跑 Android | `flutter run -d android` |
| 靜態檢查 | `flutter analyze` |
| 單元測試 | `flutter test` |
| 清快取再建 | `flutter clean && flutter pub get` |

熱重載：`flutter run` 執行中按 `r`；熱重啟按 `R`。

---

## 功能對照（與原 Swift 版）

| 功能 | 說明 |
|------|------|
| 四個分頁 | 學習 / 單字庫 / 統計 / 設定 |
| FSRS-6 | `lib/fsrs/fsrs.dart`，21 權重可在設定 → 進階排程貼上 optimizer 結果 |
| 振假名 | `lib/furigana/furigana_parser.dart` + `JapaneseText` widget |
| 匯入 | JSON / CSV / GitHub 檔案連結（限公開專案）/ 貼上 / 內建範例；重複：更新內容（預設）/ 略過 / 一併新增 |
| 重音 | 單字詳細頁與學習卡背面，在意思前面顯示重音編號，如 `[0]`、`[0] [4]`；查不到就不顯示 |
| 匯出 / 匯入學習進度 | 設定 → **匯出學習進度（完整備份）** / **匯入學習進度**：含單字、FSRS 狀態、每筆複習紀錄與設定；格式與 Swift 版 `vocab-progress-backup` 互通 |
| 匯出複習紀錄（optimizer） | 設定 → CSV（`card_id,review_time,review_rating,review_state`） |
| 匯出僅內容 | 設定 → 匯出單字內容（JSON，不含進度） |
| 難字 | 依複習紀錄診斷，可在學習選單與單字庫篩選 |

與 Swift 版刻意不同或簡化的地方：

- 儲存改為 **SQLite**，不是 SwiftData。
- 沒有 iOS **Core Text ruby** 選項（一律用自訂 Widget 排版）；備份仍保留該欄位以便和 Swift 版互通。
- iCloud Drive「記住檔案 bookmark 一鍵重匯」改為一般檔案選擇（跨平台）；Android / iOS 都可用系統檔案挑選器。
- 自他動詞對照與動詞變化表已移植（詳情頁與學習翻面背面；有對應詞時可點進對方卡片）。

---

## 專案結構

```
lib/
├── main.dart                 進入點、四個分頁
├── data/card_repository.dart SQLite
├── fsrs/                     FSRS-6 + SettingsStore
├── furigana/                 振假名解析
├── import_export/            CSV / JSON 匯入匯出
├── models/                   VocabCard、標籤、難字診斷
├── screens/                  學習、單字庫、統計、設定、匯入、編輯
└── widgets/                  翻面卡片、振假名、標籤
assets/
├── sample_vocab.json
└── sample_vocab.csv
```

匯入欄位別名、FSRS 語意、重複鍵（單字 + 讀音）與原 README 相同，可直接沿用同一份 `vocab.json` / `vocab.csv`。

---

## 疑難排解

- **`flutter doctor` 報 Xcode / CocoaPods 問題**：依提示安裝 Xcode Command Line Tools，並執行 `sudo gem install cocoapods` 或 `brew install cocoapods`，再於 `ios/` 跑 `pod install`。
- **Android 建置失敗**：確認已接受 SDK licenses：`flutter doctor --android-licenses`。
- **簽章錯誤（iOS）**：Bundle ID 不可用他人已佔用的值；免費帳號請在 Xcode 選好 Team。
- **匯入後看不到卡**：到「單字庫」下拉或切換分頁重新整理；確認檔案是 UTF-8。

---

## 授權與來源

演算法對齊 [py-fsrs](https://github.com/open-spaced-repetition/py-fsrs)（FSRS-6）。本專案為原 Swift「Vocab」app 的 Flutter 重寫，供 iOS / Android 共用。

`assets/pitch_accents.tsv` 節錄並改寫自 [Kanjium](https://github.com/mifunetoshiro/kanjium) 的重音資料（Uros O.），以 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) 授權，節錄後的檔案沿用同一授權。
