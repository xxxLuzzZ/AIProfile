---
name: qt5-ui-sandbox
description: 面向 C++11 + Qt5（兼容未来 Qt6）桌面应用的 UI 沙盒原型与 QSS 美化技能。在设计新界面、重构布局、调整 QSS 样式、排查高 DPI 显示异常或对比多套视觉方案时使用；先在独立极简沙盒中一次生成 2~3 套可运行方案，选定后再最小改动迁回主 VS 工程。
metadata:
  origin: custom-cpp-qt
---

# Qt5 UI 沙盒原型与 QSS 规范

核心理念：**别在庞大的 VS 主工程里反复改 UI 等漫长编译**。先用百行级独立沙盒一次跑出多套真实可点界面，肉眼定稿后再精准迁回主工程。

## 一、适用与不适用
- **适用**：新对话框/面板设计、老界面布局重构、QSS 主题/样式美化、高 DPI 缩放适配、多套 UI 方案比选。
- **不适用**：纯后台逻辑、仅修改 1~2 行文案或信号槽的小修（直接走 `code-change`）。

## 二、标准 4 步工作流
1. **先确认边界（最多问 3 个关键点）**：
   - 目标窗口用途、核心控件清单、分辨率/高 DPI 缩放要求；
   - 视觉风格（如深色专业工具 / 浅色原生 / 紧凑数据面板）及主工程是否已有公共色板或 `.qss`。
2. **独立沙盒一次出 2~3 套方案（只编译一次）**：
   - 在临时独立目录（绝不改动主 `.sln`/`.vcxproj`）创建极简可运行工程（单 `main.cpp` + `style.qss` + 最小 `CMakeLists.txt` 或 `.pro`）。
   - 用一个顶部切换栏（如 `QTabWidget` 或 `QComboBox`）在**同一个沙盒窗口**内集成 **2~3 套差异明显的布局/配色方案**，一次编译即可现场点击、拖拽拉伸窗口对比效果。
3. **编译核验后再交付**：
   - 严格保证 **C++11 + Qt5** 语法与 API 兼容，优先在本地实际编译通过；若当前终端无 Qt5 编译环境，明确告知用户只完成了静态 API/语法核验。
4. **定稿后最小改动迁回主工程**：
   - 用户选定方案后，按 `cpp-qt-coding-standards` 和 `code-change` 仅迁移定稿的布局与 QSS 到主工程，并清理临时沙盒。

## 三、Qt5 UI & QSS 高频避坑红线
- **严禁混入 Qt6 专有 API**：不写 `event->position()`、`QStringConverter` 等 Qt6 接口；若涉及版本差异（如 `QRegularExpression`、`Qt::SkipEmptyParts`），优先选 Qt 5.14+ 与 Qt6 通用写法，或用 `#if QT_VERSION` 注明兼容点。
- **自定义 `QWidget` 必须支持 QSS 绘制**：凡继承 `QWidget` 且依赖 QSS 背景/边框/圆角，必须重写 `paintEvent` 并调用 `QStyleOption` + `style()->drawPrimitive(QStyle::PE_Widget, &l_opt, &l_painter, this)`，否则 Qt5 下 QSS 不生效。
- **响应式布局禁用写死坐标**：统一用 `QVBoxLayout`/`QHBoxLayout`/`QGridLayout` + 合理 `sizePolicy`、弹性 `stretch` 与 `minimumSize`，禁止大量 `setGeometry` 硬编码，防中文与高 DPI 截断。
- **QSS 性能与状态刷新**：
  - 禁用全局通配符 `* { ... }` 拖慢大界面渲染，优先按 `objectName`（`#id`）或具体控件类型限定作用域；
  - 动态状态切换优先使用自定义属性选择器（如 `[state="error"]`），切换属性后必须执行 `style()->unpolish(w); style()->polish(w);`。
- **高 DPI 适配（Qt5）**：沙盒 `main()` 在构造 `QApplication` 前启用 `Qt::AA_EnableHighDpiScaling` 与 `Qt::AA_UseHighDpiPixmaps`，避免 125%/150% 缩放发虚或错位。
