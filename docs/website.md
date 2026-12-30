# 官网与 SEO 维护

官网托管在 GitHub Pages，公开入口默认显示英文。四种语言各有自己的网址。

- [English](https://ixiehao.github.io/Yomigoyomi/)
- [简体中文](https://ixiehao.github.io/Yomigoyomi/zh-hans/)
- [繁體中文](https://ixiehao.github.io/Yomigoyomi/zh-hant/)
- [日本語](https://ixiehao.github.io/Yomigoyomi/ja/)

## 本地预览

在仓库根目录使用 Python 3.9 或更高版本及 Node.js。

```sh
mkdir -p .build
preview="$(mktemp -d "$PWD/.build/site-preview.XXXXXXXX")"
./scripts/check-website.sh "$preview/Yomigoyomi"
python3 -m http.server 8641 --bind 127.0.0.1 --directory "$preview"
```

构建入口要求输出目录为空或尚未存在；不指定目录时会生成独立验证目录。它也运行月刊结构、四语译文及来源许可检查。完整的 `./scripts/check.sh` 会自动生成网站，并用原生月刊下载逻辑校验目录和摘要。

打开 [本机预览](http://127.0.0.1:8641/Yomigoyomi/)。页面文案在 `website/copy.json`，布局在 `website/page.html` 和 `website/site.css`。修改文案时同步检查四种语言。歌曲功能卡内的同作者应用推荐使用 `songsNoteBefore`、`songsNoteLink`、`songsNoteAfter` 三个文案键，链接地址由 `build.py` 的 `RELATED` 和 `RELATED_LANG` 映射；繁中页面链接到 Sing Your Way Up 的简体中文站，链接文字标明「簡體中文官網」。`check.py` 会校验每种语言恰有一条指向对应页面、`hreflang` 正确的推荐链接。

## 发布

软件公开发布后，使用 Git 和 GitHub CLI（`gh`）从对应的本地 Git tag 和 GitHub Release 生成 `website/release.json`。例如先用 `python3 scripts/release-metadata.py v0.1.25` 预览，确认版本后加 `--write` 本地更新。脚本要求正式 Release 包含两种架构 DMG 和校验文件；查询或校验失败时不会替换当前元数据。网站据此生成下载链接和版本信息。GitHub Actions 在相关变更合并到 `main` 后生成、检查并发布网页。

各页独立提供搜索标题、摘要、分享图片、标准网址、多语言互链及 `SoftwareApplication` 数据。站点地图随网页生成，供搜索引擎发现。 [站点地图](https://ixiehao.github.io/Yomigoyomi/sitemap.xml)

## 图片素材

官网和三种 README 共用 `website/assets/optimized/` 中相同语种、相同界面的 WebP。当前截图来自正式版 v0.1.23 的隔离运行环境，原始截图保存在受控素材档案中。截图从原图裁切后以无损 WebP 编码，首屏提供 720 和 1190 像素版本，点击可打开大图。使用版本目录避免旧图缓存；原有图片路径继续发布，供旧链接使用。各语言分享卡使用统一产品宣传设计与对应语言截图，输出 1200×630 PNG，声明 `image/png`。旧 JPG 路径继续保留。三语 README 的宣传图以 960×504 无损 WebP 保存于 `docs/promotion/`，GitHub 仓库社交预览采用独立英文 1280×640 PNG。

更新源截图后，在安装了 `cwebp` 和 `ffmpeg` 的环境，通过 `YOMIGOYOMI_CAPTURE_DIR` 指向截图素材目录并执行 `./scripts/optimize-website-images.sh`，然后重新生成网站并执行 `website/check.py`。图片自动检查覆盖实际格式、尺寸、首屏优先级、懒加载、响应式资源及社交标签。更新版本时应从最新正式版的隔离环境重新取图，检查裁切范围、日文正文和假名，并同步版本路径；无损转换不能恢复截图源文件已有的损失。

### 图片优化记录

2026-12-11 使用 390×844 视口、冷缓存测试旧版和优化版简体中文首页，含图标的图片请求量从 270,870 字节降至 140,626 字节；未测量 FCP 或 LCP。此结果针对当时的素材，后来更新的截图不适用该数字。
