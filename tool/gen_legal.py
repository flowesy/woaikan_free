#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""从 docs/06-合规与安全 的三篇 md 生成 lib/features/legal/legal_text.dart。

为什么要有这个脚本：三篇协议的**唯一正本在 docs**，App 内正文是它的投影。
手抄一份 Dart 常量必然漂移，而「正文即承诺」——文里写的期限、邮箱、
权限必须和实现一致。改文案的正确姿势是：

    改 md  →  python tool/gen_legal.py  →  重新构建

截取区间（文档里除了正文还有规格/待办章节，那些不该给用户看）：

    02-隐私政策.md   ## 二、政策正文  →  ## 三、与实现的对应关系
    09-免责声明.md   ## 正文          →  ## 一、落地位置
    10-服务协议.md   ## 一、协议的接受与适用范围  →  ## 附：

转换规则：
    ## / ### / #### 标题        → heading
    1. 2. 3. 编号条目           → numbered（序号保留在文本里）
    - 条目                      → bullet
    | a | b | 表格数据行        → bullet（单元格用 · 连接，表头与分隔线丢弃）
    其他连续行                  → 合并成一个 para
"""

import io
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOCS = os.path.join(ROOT, 'docs', '06-合规与安全')
OUT = os.path.join(ROOT, 'lib', 'features', 'legal', 'legal_text.dart')

# 页面顶部展示的两行日期。用户 2026-11-21 定：统一写 2026 年 12 月 1 日。
UPDATED_AT = '2026 年 12 月 1 日'
EFFECTIVE_AT = '2026 年 12 月 1 日'

SPECS = [
    {
        'file': '10-服务协议.md',
        'const': 'kTermsDoc',
        'type': 'terms',
        'title': '服务协议',
        'start': '## 一、协议的接受与适用范围',
        'end': '## 附：',
    },
    {
        'file': '02-隐私政策.md',
        'const': 'kPrivacyDoc',
        'type': 'privacy',
        'title': '隐私政策',
        'start': '## 二、政策正文',
        'end': '## 三、',
    },
    {
        'file': '09-免责声明.md',
        'const': 'kDisclaimerDoc',
        'type': 'disclaimer',
        'title': '免责声明',
        'start': '## 正文',
        'end': '## 一、落地位置',
    },
]


def clean(text):
    """去掉 markdown 的行内标记，只留人话。"""
    s = text
    # [文字](链接) → 文字
    s = re.sub(r'\[([^\]]+)\]\([^)]*\)', r'\1', s)
    # **粗体** / __粗体__
    s = s.replace('**', '').replace('__', '')
    # `代码` → 代码
    s = re.sub(r'`([^`]*)`', r'\1', s)
    return s.strip()


def is_cjk(ch):
    return '\u4e00' <= ch <= '\u9fff'


def join_text(a, b):
    """拼接软换行。

    中文之间不加空格，但「…核实身份后」+「7 个工作日内…」要补一个，
    否则生成出来是「后7 个工作日」这种夹生写法。
    """
    if not a:
        return b
    if not b:
        return a
    x, y = a[-1], b[0]
    ascii_left = x.isascii() and x.isalnum()
    ascii_right = y.isascii() and y.isalnum()
    if (is_cjk(x) and ascii_right) or (ascii_left and is_cjk(y)):
        return a + ' ' + b
    return a + b


def split_row(line):
    """把 | a | b | c | 拆成 [a, b, c]。"""
    body = line.strip()
    if body.startswith('|'):
        body = body[1:]
    if body.endswith('|'):
        body = body[:-1]
    return [clean(c) for c in body.split('|')]


def is_table_sep(line):
    """| --- | :--- | 这种分隔行。"""
    s = line.strip()
    return bool(re.fullmatch(r'\|[\s:|-]+\|?', s)) and '-' in s


def parse(lines):
    blocks = []
    para = []
    item = None          # 正在累积的列表条目文本
    item_kind = None     # 'bullet' / 'numbered'
    table_header_seen = False

    def flush_para():
        nonlocal para
        if para:
            text = ''
            for piece in para:
                text = join_text(text, piece)
            blocks.append(('para', text))
            para = []

    def flush_item():
        nonlocal item, item_kind
        if item is not None:
            blocks.append((item_kind, item))
            item = None
            item_kind = None

    for raw in lines:
        line = raw.rstrip('\n')

        # 空行：结束任何正在累积的块
        if not line.strip():
            flush_item()
            flush_para()
            table_header_seen = False
            continue

        # 水平分割线：只是排版，丢掉
        if re.fullmatch(r'\s*-{3,}\s*', line):
            flush_item()
            flush_para()
            table_header_seen = False
            continue

        # 标题（## / ### / ####）
        m = re.match(r'^(#{2,4})\s+(.*)$', line)
        if m:
            flush_item()
            flush_para()
            table_header_seen = False
            blocks.append(('heading', clean(m.group(2))))
            continue

        # 表格
        if line.lstrip().startswith('|'):
            flush_para()
            flush_item()
            if is_table_sep(line):
                table_header_seen = True
                continue
            cells = [c for c in split_row(line) if c]
            if not cells:
                continue
            if not table_header_seen:
                # 第一行是表头：字段名已经在每行的语义里，不单独展示
                table_header_seen = True
                continue
            blocks.append(('bullet', ' · '.join(cells)))
            continue

        # 表格结束（遇到非表格行）
        table_header_seen = False

        # 有序条目 1. / 2.
        m = re.match(r'^(\d+)\.\s+(.*)$', line)
        if m:
            flush_item()
            flush_para()
            item_kind = 'numbered'
            item = '%s. %s' % (m.group(1), clean(m.group(2)))
            continue

        # 无序条目 - / *（缩进也算）
        m = re.match(r'^\s{0,3}[-*]\s+(.*)$', line)
        if m:
            flush_item()
            flush_para()
            item_kind = 'bullet'
            item = clean(m.group(1))
            continue

        # 列表条目的续行（缩进）：并到上一条
        if item is not None and re.match(r'^\s{2,}\S', line):
            item = join_text(item, clean(line))
            continue

        # 其余：段落。软换行直接接上，中文不加空格。
        flush_item()
        para.append(clean(line))

    flush_item()
    flush_para()
    return blocks


def dart_str(s):
    """转成 Dart 单引号字面量。"""
    s = s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$')
    return "'%s'" % s


def emit_block(kind, text):
    return '    LegalBlock.%s(%s),' % (kind, dart_str(text))


def main():
    chunks = []
    counts = {}

    for spec in SPECS:
        path = os.path.join(DOCS, spec['file'])
        if not os.path.exists(path):
            sys.exit('找不到文档：%s' % path)
        lines = io.open(path, encoding='utf-8').read().splitlines(True)

        start, end = None, None
        for i, line in enumerate(lines):
            if start is None and line.startswith(spec['start']):
                start = i + 1
                continue
            if start is not None and line.startswith(spec['end']):
                end = i
                break
        if start is None:
            sys.exit('%s 里找不到起始标记：%s' % (spec['file'], spec['start']))
        if end is None:
            sys.exit('%s 里找不到结束标记：%s' % (spec['file'], spec['end']))

        blocks = parse(lines[start:end])
        if not blocks:
            sys.exit('%s 截取出来的正文是空的' % spec['file'])

        # 校验：残留 markdown 痕迹说明清洗漏了，宁可失败也不要生成脏正文
        for kind, text in blocks:
            for bad in ('|', '**', ']('):
                if bad in text:
                    sys.exit('%s 残留标记 %r：%s' % (spec['file'], bad, text[:60]))

        counts[spec['file']] = len(blocks)
        body = '\n'.join(emit_block(k, t) for k, t in blocks)
        chunks.append(
            'const LegalDoc %s = LegalDoc(\n'
            '  type: LegalType.%s,\n'
            "  title: '%s',\n"
            '  blocks: [\n%s\n  ],\n);\n' %
            (spec['const'], spec['type'], spec['title'], body)
        )

    header = """// GENERATED FILE — 不要手改。
//
// 由 `tool/gen_legal.py` 从 `docs/06-合规与安全/` 的三篇 md 生成。
// 改文案的正确姿势：改 md → 跑 `python tool/gen_legal.py` → 重新构建。
// 手改这个文件会在下次生成时被整份覆盖，而且会让 App 内正文与文档脱节。
//
// ignore_for_file: lines_longer_than_80_chars

import 'legal_models.dart';

/// 页面顶部的两行日期，三篇共用（改这里就三篇一起变）。
const String kLegalUpdatedAt = '%s';
const String kLegalEffectiveAt = '%s';

/// 联系方式。正文里出现邮箱的地方都写这个，改一处全变。
const String kLegalContact = 'flowesy@qq.com';

""" % (UPDATED_AT, EFFECTIVE_AT)

    io.open(OUT, 'w', encoding='utf-8', newline='\n').write(
        header + '\n'.join(chunks)
    )

    total = sum(counts.values())
    print('已生成 %s' % os.path.relpath(OUT, ROOT))
    for k, v in counts.items():
        print('  %-22s %3d 块' % (k, v))
    print('  合计 %d 块' % total)


if __name__ == '__main__':
    main()
