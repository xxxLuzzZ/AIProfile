---
name: cpp-qt-coding-standards
description: 面向 C++（兼容 C++11 及以上）与 Qt5/Qt6 项目的工程编码规范。聚焦低资源开销、高性能、类型安全、零内存泄漏与防崩溃，并强制执行统一命名规范、函数头注释与最小改动约定。
metadata:
  origin: custom-cpp-qt
---

# C++ & Qt5/Qt6 工程编码规范

面向通用 C++（以 **C++11** 为基线，兼容 C++14/17/20）及 **Qt 5 / Qt 6** 项目的实战规范。核心目标：**资源开销小、运行高效、编译期类型安全、杜绝内存泄漏与运行时崩溃**。

> **冲突处理原则**：**命名规范优先使用当前文件的风格**；修改现有文件时，若本规范的排版与目标文件已有风格冲突，优先跟随当前文件已有风格，保持局部一致性与最小改动；新增独立模块时严格执行本规范。

> **C++ 标准版本自适应原则（自动识别，无需每次重复说明）**：
> 1. 编写或修改代码前，先查看项目构建配置（`CMakeLists.txt` 中的 `CMAKE_CXX_STANDARD` / `target_compile_features`、`.pro` 中的 `CONFIG += c++17`、`.vcxproj` 中的 `LanguageStandard`）或当前文件已使用的标准特征；若项目未指定且无外部说明，默认以 **C++11** 保底，确保可编译。
> 2. 当确认项目启用更高标准时，**主动采用对应版本的零开销与类型安全特性**（优先于旧式写法）：
>    - **C++14+**：使用 `std::make_unique`、`std::exchange` 替代手动 `new` 移交与临时变量交换。
>    - **C++17+**：只读字符串参数优先 `std::string_view`（消除临时 `std::string` 堆分配）；可选返回值优先 `std::optional`（避免指针/输出参数）；多锁用 `std::scoped_lock`；防 Qt/STL 容器遍历 detach 用 `std::as_const`；编译期分支用 `if constexpr`。
>    - **C++20+**：只读或可写连续内存切片参数优先 `std::span`（零拷贝传递数组/`std::vector` 子区间）；模板约束优先使用 `concepts`。

---

## 一、命名规范、注释与通用约定（强制）

### 1.1 变量与标识符命名（强制）

| 类别 | 规范 / 前缀 | 示例 |
| --- | --- | --- |
| 全局变量、文件作用域 `static` 变量 | `g_` | `g_taskQueue`、`g_maxRetryCount` |
| 类 / 结构体成员变量 | `m_` | `m_fd`、`m_bufferSize`、`m_isRunning` |
| 局部临时变量、函数内中间量 | `l_` | `l_ret`、`l_index`、`l_packetLen` |
| 函数参数 | 不加前缀，使用描述性名称 | `filePath`、`timeoutMs`（若文件已有指针参数加 `p_` 习惯可跟随） |
| 常量 / 宏 | 全大写下划线 | `MAX_BUFFER_SIZE`、`DEFAULT_TIMEOUT_MS` |
| 函数名 / 类名 / 结构体 / 枚举名 | 大驼峰（PascalCase） | `ParseConfigFile`、`SocketClient`、`ErrorCode` |

- 前缀之后使用小驼峰或小写下划线保持统一，优先跟随当前文件已有写法。
- **同一函数内新增的所有局部变量必须统一加 `l_`**，禁止一半带前缀、一半不带前缀。
- 避免在变量名中过度编码具体数值类型（如匈牙利命名法 `iCount`、`dwSize`），但可保留项目约定的指针 `p_` 前缀。

### 1.2 函数头注释（新增函数必须写，写在 `.cpp` / `.cc` 实现处）

新增函数时，在 `.cpp` / `.cc` 实现处函数定义正上方编写完整头注释；头文件声明处不重复编写。

```cpp
/*******************************************************************************
 * 函数名称: ParseConfigFile
 * 功能描述: 从指定路径读取配置文件并解析为结构体，文件不存在时返回错误码
 * 参数说明: p_path [in]  配置文件绝对路径，不可为 nullptr
 *           p_out  [out] 解析结果，由调用方负责释放
 * 返 回 值: 0 成功；-1 参数非法；-2 文件打开失败；-3 格式错误
 * 新增时间: 2026-11-18
 ******************************************************************************/
int ParseConfigFile(const char *p_path, Config *p_out)
{
    ...
}
```

- **新增时间**：填写该函数首次编写的日期（`YYYY-MM-DD`），不确定当天日期时先查询系统时间，严禁编造。
- **修改记录**：修改已有函数时，**不改动原“新增时间”**，在注释块末尾追加一行：
  `* 修改记录: 2026-11-20 增加 p_out 为空判断`
- **功能描述**：说清做什么以及**关键副作用**（如加锁、堆分配、阻塞 I/O、写文件、启动线程）。
- **参数说明**：用 `[in]` / `[out]` / `[in,out]` 标注方向，指针参数注明是否允许为 `nullptr`。
- **返 回 值**：逐一列出错误码含义；`void` 函数填写 `无`。
- **已存在的旧函数**：无需补写头注释，除非用户明确要求。

### 1.3 排版与改动边界

- **缩进与大括号**：4 个空格缩进，禁用 Tab；左大括号独占一行（Allman 风格）。当前文件是其他风格时跟随文件。
- **指针声明**：星号紧贴变量名，如 `char *p_buf`。
- **头文件保护**：优先 `#pragma once`；项目已有 `#ifndef` include guard 则跟随项目。头文件必须自包含，**禁止在头文件全局作用域写 `using namespace`**，禁止在头文件定义非 `inline` 全局对象。
- **复用与边界**：
  - 新增函数前先搜索代码库是否已有可复用实现。
  - **不擅自修改文件编码（UTF-8 / GBK）和换行符（CRLF / LF）**。
  - **不引入新第三方库、不修改构建脚本**（CMakeLists / `.pro`），除非用户先同意。
  - **改动保持最小**：不改无关代码、不整文件格式化、不批量重命名、不顺手重构。

---

## 二、防内存泄漏与防崩溃（零容忍红线）

### 2.1 RAII 与成对释放

- **资源即对象（RAII）**：文件句柄、Socket、互斥锁、动态内存优先由栈上 RAII 对象托管，确保任何异常或早返回路径都能自动释放。
- **成对管理与失败路径检查**：手动管理时严格成对（`new`/`delete`、`new[]`/`delete[]`、`malloc`/`free`、`open`/`close`）。**每条提前 `return` 的失败分支都必须清理此前已申请的资源**，推荐使用单一退出点或 RAII 守卫避免遗漏。
- **禁止单表达式多资源分配**：不要在同一行表达式中创建两个未托管的裸资源（如 `Foo(new A(), new B())`），防止后者失败或抛异常时前者泄漏。

### 2.2 智能指针选型（低开销优先）

1. **能栈上分配就不用堆分配**（零堆分配开销、零泄漏风险）。
2. **独占所有权用 `std::unique_ptr`**（几乎零额外开销；C++11 无 `std::make_unique` 时可结合项目已有封装或立即移交 `unique_ptr`）。
3. **仅在确需共享所有权时才用 `std::shared_ptr`**（存在控制块分配与原子引用计数开销），且存在双向引用时必须用 **`std::weak_ptr`** 打破循环引用。
4. **裸指针与引用仅作“不拥有所有权的观察者”**：绝不通过裸指针转移所有权，也不对非己所有的裸指针执行 `delete`。

### 2.3 悬空指针、悬空引用与容器失效

- **绝不返回局部对象的指针或引用**。
- **容器修改导致迭代器/引用失效**：
  - 对 `std::vector` / `QVector` / `QList` 调用 `push_back`、`insert`、`resize`、`erase` 后，之前持有的元素指针、引用和迭代器均视为失效，禁止继续使用。
  - 边遍历边删除必须使用安全写法：`l_it = l_vec.erase(l_it);`，严禁在 range-for 循环中删除当前容器元素。
- **异步与线程生命周期**：
  - 传入后台线程、定时器、异步回调的 lambda **严禁按引用捕获局部变量**，也不要直接捕获裸 `this`（若对象可能先销毁，应捕获 `std::weak_ptr` 或在 Qt 中绑定接收者上下文/`QPointer`）。
  - **先停任务再析构**：含线程或定时器的类，析构函数中必须先停止定时器、通知线程退出并 `join()`/`wait()`，再释放其他成员变量。

### 2.4 空指针、越界与未定义行为（UB）防御

- **入口校验与判空**：对外接口与指针参数在解引用前必须校验非空并早返回；`dynamic_cast` / `qobject_cast` 转换结果必须判空后再使用。
- **数组与容器越界**：访问下标前必须校验 `0 <= l_idx && l_idx < l_size`；不确定边界时优先使用 `.at()` 或安全封装，避免 `operator[]` 越界踩内存。
- **构造与初始化**：
  - 所有局部变量与类成员变量在声明或构造初始化列表中初始化，杜绝未初始化读取。
  - 遵循**零法则（Rule of Zero）**或**五法则（Rule of Five）**：若自定义了析构函数、拷贝/移动构造或赋值运算符之一，必须显式处理其余全部成员（或显式 `= delete` 禁止拷贝/移动）。
  - 禁止在构造函数与析构函数中调用虚函数。
  - 基类析构函数必须为 `public virtual` 或 `protected` 非虚；多态基类禁用公有拷贝/赋值，防止对象切片。
  - 禁止对非平凡类型（含虚函数、`std::string`、`QString`、容器等）使用 `memset` / `memcpy`。

---

## 三、低资源开销与高效编码

### 3.1 控制堆分配与隐式拷贝

- **预分配容量**：已知或可估算元素数量时，对 `std::vector`、`std::string`、`QVector`、`QByteArray` 提前调用 **`reserve()`**，消除多次倍增扩容与内存搬移。
- **原地构造与移动语义**：
  - 优先使用 `emplace_back` / `emplace` 替代 `push_back` 构造临时对象。
  - 大对象转移所有权使用 `std::move`，自定义移动构造/移动赋值务必标注 **`noexcept`**（否则 `std::vector` 扩容时不敢移动只能退化为拷贝）。
- **热循环复用缓冲**：不要在高频循环体内反复创建和销毁 `std::string` / `std::vector` / `QByteArray`，应提到循环外定义并在每次迭代调用 `clear()` 复用其 `capacity`。
- **遍历加引用**：只读遍历容器一律使用 `for (const auto &l_item : container)`，禁止漏写 `&` 导致每轮拷贝。

### 3.2 轻量级函数、回调与编译期计算

- **参数与返回值**：
  - 内置数值、指针等轻量类型按值传递；只读大对象按 `const &` 传递；需要消费所有权的字符串/容器可按值传递后 `std::move`（或提供 `const &` 重载）。
  - 多个输出值优先返回小型结构体，减少大量输出指针/引用参数。
  - 注意不要对返回值写 `const T`，这会抑制移动语义。
- **避开重型包装开销**：热路径上慎用 `std::function`（超出 SBO 小对象缓冲区会触发堆分配），优先使用模板回调或函数指针。
- **编译期计算与常量**：可在编译期确定的常量与尺寸使用 `constexpr`（C++11 可用于单 return 函数和编译期常量）与 `static_assert`，减少运行期分支与内存占用。
- **内存布局友好**：高频遍历的数据优先使用连续内存容器（`std::vector` / `std::array`），避免 `std::vector<std::unique_ptr<T>>` 这类指针追逐；结构体成员按从大到小对齐排列可减少内存空洞。
- **I/O 缓冲**：控制台/日志输出使用 `'\n'` 而非 `std::endl`，避免强制刷盘/刷缓冲区。

### 3.3 并发与最小锁粒度

- **RAII 锁且必须命名**：使用 `std::lock_guard<std::mutex> l_lock(m_mutex);` 或 `QMutexLocker l_locker(&m_mutex);`，**严禁写无名临时锁对象**（会当场构造并立即析构解锁）。
- **多锁防死锁**：C++11 下同时获取多把锁使用 `std::lock(l_m1, l_m2);` 配合 `std::adopt_lock`；C++17+ 可用 `std::scoped_lock`。
- **最小持锁时间**：先在锁外完成数据准备/计算，仅在读写共享数据时加锁；**绝不在持锁期间调用未知回调函数、发同步信号或执行阻塞 I/O**。
- **条件等待**：`condition_variable::wait` / `QWaitCondition` 必须配合循环或条件谓词防止虚假唤醒；禁用 `volatile` 进行线程同步。

### 3.4 低开销错误处理

- 默认推荐使用**零开销的错误码（`int` / `enum class`）或状态结构体**返回结果（与函数头注释中的错误码规范保持一致）。
- 在禁用异常（`-fno-exceptions`）或 Qt 信号槽/事件循环边界中**严禁抛出异常**（异常穿透 Qt 事件循环会直接 `std::terminate` 崩溃）。
- 若项目明确启用异常：使用继承自 `std::runtime_error` 的自定义异常类型，按值抛出、按 `const &` 捕获，且析构函数、`swap` 和 `noexcept` 函数内绝不漏出异常。

---

## 四、类型安全强化

- **作用域枚举**：优先使用 `enum class` 替代无作用域 `enum`，防止枚举名污染外层作用域与隐式转成 `int`。
- **显式空指针**：统一使用 `nullptr`，禁止使用 `0` 或 `NULL`（注：仅在注释文本描述或纯 C 接口兼容时按文件风格处理）。
- **显式构造与转换**：单参数构造函数以及 C++11 下的 `operator bool()` 均应加 `explicit`，防止意外隐式类型转换。
- **禁用 C 风格强转与窄化转换**：禁止 `(int)x` 这类 C 风格强转，按意图使用 `static_cast`、`const_cast`、`reinterpret_cast`；警惕有符号与无符号混用及精度截断（开启 `-Wconversion` / `-Wsign-compare` 排查）。
- **强类型参数与编译期约束**：易传反的同底层类型参数（如毫秒超时与字节大小、不同业务 ID）应封装为轻量 `struct` 或不同 `enum class`；模板在 C++11 下用 `<type_traits>` + `static_assert` 约束参数类型，C++20 可用 `concepts`。

---

## 五、Qt 5 & Qt 6 专项规范

> 开始编写或修改 Qt 代码前，先确认项目当前使用的主版本（Qt 5 或 Qt 6）以及构建方式（CMake / qmake）。

### 5.1 `QObject` 对象树与内存防双释放

- **对象树唯一所有权**：凡是指定了 `parent` 的 `QObject` 派生类，其生命周期由父对象托管，**严禁再将其放入 `std::unique_ptr`、`std::shared_ptr` 或 `QScopedPointer`**，否则必然引发 Double Free 崩溃。
- **无 `parent` 对象**：栈上创建需确保生命周期覆盖所有异步/信号连接；堆上创建且无 `parent` 时必须使用 `QScopedPointer` / `std::unique_ptr` 托管，或确保各退出分支调用 `delete` / `deleteLater()`。
- **跨线程销毁**：在工作线程中销毁属于其他线程（尤其是主线程）的 `QObject` 时，必须通过 `deleteLater()` 或信号槽安全销毁，禁止直接跨线程 `delete`。

### 5.2 信号槽类型安全与防野指针崩溃

- **强制函数指针连接语法**：
  ```cpp
  // 好：编译期检查信号与槽签名匹配，且绑定接收者上下文
  connect(m_pSocket, &QTcpSocket::readyRead, this, &SocketClient::OnReadyRead);

  // 禁止：旧版字符串宏在运行期才报错，无类型安全
  // connect(m_pSocket, SIGNAL(readyRead()), this, SLOT(OnReadyRead()));
  ```
- **Lambda 槽必须传上下文对象**：使用 lambda 接收信号时，第三个参数必须传入 `receiver`（如 `this`），确保 `receiver` 销毁后连接自动断开，防止触发野指针崩溃：
  ```cpp
  connect(m_pTimer, &QTimer::timeout, this, [this]()
  {
      OnTimeoutTick();
  });
  ```
- **重载信号连接**：Qt 5.7+ 与 Qt 6 统一优先使用 `QOverload<ArgType>::of(&Class::SignalName)`（C++11 下也适用 `QOverload`，若需兼容更早 Qt5 版本则用 `static_cast<void (Class::*)(ArgType)>(&Class::SignalName)`）。

### 5.3 Qt 容器、字符串与防隐式拷贝（Detach）

- **避免非 `const` 遍历触发 Write-On-Copy（detach）**：Qt 的 `QVector`、`QList`、`QMap`、`QByteArray` 采用隐式共享，如果对非 `const` 容器使用 range-for 或非 `const` 迭代器，**即使只读也会触发深拷贝和原子计数开销**！
  - 左值非 `const` 容器遍历：Qt5 使用 `qAsConst(l_list)`，Qt6（及 C++17）使用 `std::as_const(l_list)`；或提前定义为 `const` 引用后再遍历。
- **减少字符串堆分配**：
  - 常量字符串构建 `QString` 优先使用 `QStringLiteral("...")`（编译期生成只读数据），在对比/拼接支持时优先 `QLatin1String("...")`（Qt6 中可用 `QLatin1StringView`）。
  - 向 `QByteArray` / `QString` 追加多段内容前先 `reserve()`，避免多次重分配。
- **Qt 容器选型**：
  - Qt5 中序列容器优先 `QVector`（连续内存，缓存友好）或 `std::vector`；Qt6 中 `QVector` 已是 `QList` 的别名（均为连续数组语义），纯算法/非 Qt 接口数据优先 `std::vector` 更轻量且无隐式共享原子操作开销。

### 5.4 Qt 5 与 Qt 6 核心差异避坑对照

编写或迁移双版本兼容代码时，注意以下高频差异（不要混用已移除 API）：

| 场景 | Qt 5 写法 | Qt 6 写法 / 兼容建议 |
| --- | --- | --- |
| 字符串分割行为 | `QString::SkipEmptyParts` | **`Qt::SkipEmptyParts`**（Qt 5.14+ 已支持，双版本推荐） |
| 正则表达式 | `QRegExp` | **`QRegularExpression`**（Qt 5/6 通用，`QRegExp` 在 Qt6 已移除） |
| 递归互斥锁 | `QMutex(QMutex::Recursive)` | **`QRecursiveMutex`**（Qt 5.14+ 已支持） |
| 只读遍历防 detach | `qAsConst(container)` | **`std::as_const(container)`**（C++17 / Qt6 推荐，`qAsConst` 已弃用） |
| 鼠标事件坐标 | `event->pos()` / `globalPos()` | **`event->position().toPoint()` / `globalPosition()`** |
| QVariant 类型判断 | `var.type() == QVariant::Int` | **`var.typeId() == QMetaType::Int`**（或 `metaType().id()`） |
| 编码转换（UTF-8/GBK） | `QTextCodec` | Qt6 中 `QTextCodec` 移至 `Qt5Compat`；新代码优先 UTF-8（`toUtf8()`/`fromUtf8()`）或 `QStringConverter` |
| 线程/状态管理 | `QThread` | 退出前必须 `requestInterruption()` / `quit()` + `wait()`，禁止直接 `terminate()` |

### 5.5 UI 线程与跨线程边界

- **严禁在非 GUI 线程创建、读写或刷新 `QWidget` 及其子类**。
- 跨线程传递数据通过 `Qt::QueuedConnection` 信号槽或 `QMetaObject::invokeMethod`，传递的数据类型若为自定义结构体且需跨线程队列传递，记得注册 `qRegisterMetaType<MyType>("MyType");`（并在 Qt6/Qt5 中满足可拷贝构造要求）。

---

## 六、标准示范示例

```cpp
// WidgetHeader.h
#pragma once

#include <QObject>
#include <QString>
#include <vector>

class QTimer;

class DataProcessor : public QObject
{
    Q_OBJECT

public:
    explicit DataProcessor(int maxItems, QObject *p_parent = nullptr);
    ~DataProcessor() override;

    DataProcessor(const DataProcessor &) = delete;
    DataProcessor &operator=(const DataProcessor &) = delete;

    int AppendBatch(const std::vector<int> &items);

private slots:
    void OnFlushTimeout();

private:
    int m_maxItems;
    QTimer *m_pFlushTimer;          // 由 QObject 对象树托管，不用智能指针重复包装
    std::vector<int> m_buffer;
};
```

```cpp
// WidgetHeader.cpp
#include "WidgetHeader.h"
#include <QTimer>

namespace
{
constexpr int FLUSH_INTERVAL_MS = 1000;
}

/*******************************************************************************
 * 函数名称: DataProcessor
 * 功能描述: 初始化数据处理器并创建周期刷新定时器，预分配内部缓冲区容量
 * 参数说明: maxItems [in] 最大缓存条目数，须大于 0
 *           p_parent [in] Qt 父对象指针，可为 nullptr
 * 返 回 值: 无
 * 新增时间: 2026-11-18
 ******************************************************************************/
DataProcessor::DataProcessor(int maxItems, QObject *p_parent)
    : QObject(p_parent)
    , m_maxItems(maxItems > 0 ? maxItems : 1)
    , m_pFlushTimer(new QTimer(this))
{
    m_buffer.reserve(static_cast<std::size_t>(m_maxItems));

    connect(m_pFlushTimer, &QTimer::timeout, this, &DataProcessor::OnFlushTimeout);
    m_pFlushTimer->start(FLUSH_INTERVAL_MS);
}

/*******************************************************************************
 * 函数名称: ~DataProcessor
 * 功能描述: 停止定时器并清理缓冲区
 * 参数说明: 无
 * 返 回 值: 无
 * 新增时间: 2026-11-18
 ******************************************************************************/
DataProcessor::~DataProcessor()
{
    if (m_pFlushTimer != nullptr)
    {
        m_pFlushTimer->stop();
    }
}

/*******************************************************************************
 * 函数名称: AppendBatch
 * 功能描述: 将输入条目批量追加到内部缓冲区，超出容量上限时拒绝写入
 * 参数说明: items [in] 待追加的整型数据列表
 * 返 回 值: 0 成功；-1 输入为空；-2 超出最大容量限制
 * 新增时间: 2026-11-18
 ******************************************************************************/
int DataProcessor::AppendBatch(const std::vector<int> &items)
{
    if (items.empty())
    {
        return -1;
    }

    const std::size_t l_newSize = m_buffer.size() + items.size();
    if (l_newSize > static_cast<std::size_t>(m_maxItems))
    {
        return -2;
    }

    for (const int l_value : items)
    {
        m_buffer.emplace_back(l_value);
    }

    return 0;
}

/*******************************************************************************
 * 函数名称: OnFlushTimeout
 * 功能描述: 定时器触发时清空复用当前缓冲区（保留已分配容量以减少堆分配）
 * 参数说明: 无
 * 返 回 值: 无
 * 新增时间: 2026-11-18
 ******************************************************************************/
void DataProcessor::OnFlushTimeout()
{
    if (m_buffer.empty())
    {
        return;
    }

    // 处理完成后 clear() 复用 capacity，避免反复释放与重新分配
    m_buffer.clear();
}
```

---

## 七、提交前快速检查清单

在完成或审查 C++ / Qt 代码前，逐项核对：

- [ ] **命名一致**：全局/静态 `g_`、成员 `m_`、局部变量全加 `l_`、参数无多余前缀、函数/类大驼峰、常量/宏全大写下划线
- [ ] **头注释完整**：新增函数已在 `.cpp` 实现上方写完整头注释（含正确 `新增时间`、参数方向、`void` / 错误码含义、副作用）；修改旧函数已追加 `修改记录`
- [ ] **排版与改动边界**：4 空格缩进、左大括号独占一行、`*` 紧贴变量名；未改动文件编码/换行符，未动无关代码
- [ ] **零泄漏与防双释放**：资源全走 RAII 或每条失败分支成对释放；带 `parent` 的 `QObject` 未重复包智能指针；`shared_ptr` 无循环引用
- [ ] **防崩溃检查**：指针解引用及 `dynamic_cast`/`qobject_cast` 已判空；容器无越界与修改后迭代器失效；线程/定时器析构前已安全停止等待；异步/lambda 槽已绑定上下文对象
- [ ] **低开销检查**：容器已合理 `reserve()`；循环体无重复堆分配；遍历使用 `const auto &`（Qt 容器已防 detach）；优先栈对象与移动语义（`noexcept`）
- [ ] **类型安全与 Qt 兼容**：使用 `enum class`、`nullptr`、`explicit`、C++ 命名强转；Qt `connect` 使用函数指针语法，无 Qt5/Qt6 冲突 API
- [ ] **编译器与工具验证**：建议开启 `-Wall -Wextra`（MSVC `/W4`）零警告，关键模块经 ASan / UBSan 测试通过
