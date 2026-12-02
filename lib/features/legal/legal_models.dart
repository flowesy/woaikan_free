/// 协议正文的数据模型。
///
/// 为什么不直接渲染 Markdown：三篇正文是「章节标题 + 段落 + 列表」的
/// 极简结构，为了它引入 markdown 依赖（加包体、加解析开销）不值当。
/// 这里用三种块把结构固定下来，正文内容由 `tool/gen_legal.py` 从
/// `docs/06-合规与安全/*.md` 生成，保证「文档即正文」不漂移。
library;

/// 正文块类型。
///
/// - [heading] 章节标题（`一、我们收集哪些信息`）
/// - [para] 普通段落
/// - [bullet] 无序条目，渲染时前面加 `·`
/// - [numbered] 有序条目，**序号写在文本里**（正文有「依据本声明第四条」
///   这种交叉引用，把序号剥掉就断链了），渲染时不加圆点
enum LegalBlockKind { heading, para, bullet, numbered }

class LegalBlock {
  const LegalBlock.heading(this.text) : kind = LegalBlockKind.heading;
  const LegalBlock.para(this.text) : kind = LegalBlockKind.para;
  const LegalBlock.bullet(this.text) : kind = LegalBlockKind.bullet;
  const LegalBlock.numbered(this.text) : kind = LegalBlockKind.numbered;

  final LegalBlockKind kind;
  final String text;
}

/// 三篇协议，用来做跳转与埋点区分。
enum LegalType { terms, privacy, disclaimer }

/// 一篇完整的协议文档。
class LegalDoc {
  const LegalDoc({
    required this.type,
    required this.title,
    required this.blocks,
  });

  final LegalType type;

  /// 页面标题：`服务协议` / `隐私政策` / `免责声明`。
  final String title;

  final List<LegalBlock> blocks;
}
