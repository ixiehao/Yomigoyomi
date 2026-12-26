# 官网与 SEO 维护

官网托管在 GitHub Pages，公开入口默认显示英文。四种语言各有自己的网址。

- [English](https://ixiehao.github.io/Yomigoyomi/)
- [简体中文](https://ixiehao.github.io/Yomigoyomi/zh-hans/)
- [繁體中文](https://ixiehao.github.io/Yomigoyomi/zh-hant/)
- [日本語](https://ixiehao.github.io/Yomigoyomi/ja/)

## 本地预览

在仓库根目录使用 Python 3.9 或更高版本。

```sh
python3 website/build.py .build/site-preview/Yomigoyomi
python3 website/check.py .build/site-preview/Yomigoyomi
python3 -m http.server 8641 --bind 127.0.0.1 --directory .build/site-preview
```

打开 [本机预览](http://127.0.0.1:8641/Yomigoyomi/)。页面文案在 `website/copy.json`，布局在 `website/page.html` 和 `website/site.css`。修改文案时同步检查四种语言。歌曲功能卡内的同作者应用推荐使用 `songsNoteBefore`、`songsNoteLink`、`songsNoteAfter` 三个文案键，链接地址由 `build.py` 的 `RELATED` 和 `RELATED_LANG` 映射；繁中页面链接到 Sing Your Way Up 的简体中文站，链接文字标明「簡體中文官網」。`check.py` 会校验每种语言恰有一条指向对应页面、`hreflang` 正确的推荐链接。

## 发布

软件公开发布后，按 GitHub Release 的记录更新 `website/release.json` 中的版本、最低 macOS 版本和两个 DMG 的字节数。网站据此生成下载链接和版本信息。GitHub Actions 在相关变更合并到 `main` 后生成、检查并发布网页。

各页独立提供搜索标题、摘要、分享图片、标准网址、多语言互链及 `SoftwareApplication` 数据。站点地图随网页生成，供搜索引擎发现。 [站点地图](https://ixiehao.github.io/Yomigoyomi/sitemap.xml)

## 图片素材

官网和三种 README 共用 `website/assets/optimized/` 中相同语种、相同界面的 WebP。当前截图来自正式版 v0.1.23 的隔离运行环境，原始截图归档在 `Assets/captures/v0.1.23/`。截图从原图裁切后以无损 WebP 编码，首屏提供 720 和 1190 像素版本，点击可打开大图。使用版本目录避免旧图缓存；原有图片路径继续发布，供旧链接使用。各语言分享卡使用统一产品宣传设计与对应语言截图，输出 1200×630 PNG，声明 `image/png`。旧 JPG 路径继续保留。三语 README 的宣传图以 960×504 无损 WebP 保存于 `docs/promotion/`，GitHub 仓库社交预览采用独立英文 1280×640 PNG。

更新源截图后，在安装了 `cwebp` 和 `ffmpeg` 的环境执行 `./scripts/optimize-website-images.sh`，然后重新生成网站并执行 `website/check.py`。图片自动检查覆盖实际格式、尺寸、首屏优先级、懒加载、响应式资源及社交标签。更新版本时应从最新正式版的隔离环境重新取图，检查裁切范围、日文正文和假名，并同步版本路径；无损转换不能恢复截图源文件已有的损失。

### 2026-12-11 旧版图片优化测量

在 390×844 本机浏览器视口，用不同 URL 路径模拟冷缓存，访问同一个简体中文首页，两次旧版和三次新版均返回 200。浏览器在首屏时也预取了三张懒加载工具条，实际各请求 5 张页面图片，另请求 1 个 favicon。含 favicon 的图片字节数从 270,870 降至 140,626；其中 Logo 与主图从 224,802 降至 86,120。图片字节按服务端文件大小计算，不含 HTML、CSS 和 HTTP 头；没有采集 FCP/LCP 时间。

整页五张图片（不含 favicon）按相同口径：英文 280,991→147,628 字节，简体中文 267,528→137,284，繁體中文 267,109→136,192，日文 277,459→145,392。README 与官网共用主图和三张工具条，README 单独的三张歌词图分别为英文 96,826→98,864、简体 89,988→91,952、繁體 90,231→92,750 字节；无损转换略增大。四张分享图分别为 182,030、172,852、171,978、184,650 字节，均未改变，不计入普通页面加载。

当时的资源存储与请求量分开计算：四语网站引用的图片集合（含 4 组主图的桌面及手机版本、12 张工具条、Logo 和 favicon）为 1,365,284 字节；此前对应集合为 896,758 字节。新增移动变体与无损编码增加了发布存储，但页面只下载所需版本。上述网站集合还供 README 复用，不重复计入 README 独有素材；README 独有的歌词图及专用 208 像素 Logo 为 293,188 字节，之前的独有歌词图为 277,045 字节。四张当时未改变的分享 JPEG 合计 711,510 字节。旧版已公开图片另行保留以兼容外链。
