# Mazda Terminal

iOS 终端 APP（SwiftUI，iOS 17+，无第三方依赖）。

## 编译

工程用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 生成，仓库只存 `project.yml` 与源码。

本地（需 macOS + Xcode）：

```bash
brew install xcodegen
xcodegen generate
open MazdaTerminal.xcodeproj
```

云编译：推送后 `.github/workflows/ios-build.yml` 自动触发，未签名构建打包 `.ipa` 上传为 Actions artifact。

未签名 `.ipa` 只能侧载，不能上架 App Store。
