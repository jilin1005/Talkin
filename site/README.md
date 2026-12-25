# Talkin 官网

GitHub Pages 发布的是 main 分支下的 `docs/`。页面、滚动控制和主题切换分别在 `docs/index.html`、`docs/motion.js`、`docs/site.js`。

人物和电脑模型在 `site/figures.js`，场景、灯光和文字方块在 `site/scene.js`。修改场景后，在仓库根目录运行：

    npm ci --prefix site
    npm --prefix site run build
    python3 -m http.server 8173 --bind 127.0.0.1 --directory docs

打开 http://127.0.0.1:8173/ 检查七幕、左右人物互动及暂停。提交源码和打包后的 `docs/stage.js`。网页不依赖外部 CDN；禁用 WebGL 时使用 `docs/assets/duo.webp`。
