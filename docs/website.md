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

打开 [本机预览](http://127.0.0.1:8641/Yomigoyomi/)。页面文案在 `website/copy.json`，布局在 `website/page.html` 和 `website/site.css`。修改文案时同步检查四种语言。

## 发布

软件公开发布后，按 GitHub Release 的记录更新 `website/release.json` 中的版本、最低 macOS 版本和两个 DMG 的字节数。网站据此生成下载链接和版本信息。GitHub Actions 在相关变更合并到 `main` 后生成、检查并发布网页。

各页独立提供搜索标题、摘要、分享图片、标准网址、多语言互链及 `SoftwareApplication` 数据。站点地图随网页生成，供搜索引擎发现。 [站点地图](https://ixiehao.github.io/Yomigoyomi/sitemap.xml)
