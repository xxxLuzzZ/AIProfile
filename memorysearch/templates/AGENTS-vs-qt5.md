# 项目开发与验收护栏（VS + C++11 + Qt5）

## 1. 技术栈硬约束（严禁突破）
- **语言标准**：严格 **C++11**（禁止 C++14/17/20 特性，如 `std::make_unique`、`std::string_view`、`std::optional`、结构化绑定等）。
- **Qt 版本**：严格 **Qt 5.x**（填写具体版本如 `Qt 5.15.2`），禁止引入 Qt6 专有 API。
- **编译器与编码**：Visual Studio `<如 VS2019 / msvc2019_64>`；保持原文件编码（`<如 UTF-8 BOM / GBK>`）与换行符（CRLF），严禁批量改编码。

## 2. 自动化构建与验收命令（改完代码必须实跑）
> 填写本机真实路径后生效。修改代码后必须执行对应构建命令并确认 **0 Error**，只看代码不算验收通过。
- **Debug 编译**：
  `msbuild "<xxx.sln>" /p:Configuration=Debug /p:Platform=x64 /m /nologo`
- **Release 编译**：
  `msbuild "<xxx.sln>" /p:Configuration=Release /p:Platform=x64 /m /nologo`
- **单元测试（如有）**：
  `<填写 QTest / gtest 可执行文件路径或测试命令>`

## 3. 修改边界与关键目录
- **源码目录**：`<如 src/>`
- **UI / QSS 目录**：`<如 ui/、resources/qss/>`
- **只读禁改目录**：`<如 third_party/、GeneratedFiles/、x64/>`（严禁擅自修改 `.sln` / `.vcxproj` 除非用户明确同意）。

## 4. 失败记忆联动（按需读取，不每轮加载）
- 遇到复杂/高风险任务，或同一问题连续返工 ≥2 次时，先检查本项目对应的 `IMPOSSIBLE.md`（位于 `<D:/ai-profile/memorysearch/projects/<项目名>/IMPOSSIBLE.md>` 或项目根目录）是否有同类失败记录与避坑条件。
- 若任务最终确认受限于规则缺失或模型能力无法完成，经用户同意后向 `IMPOSSIBLE.md` 追加一条 4 行记录。
