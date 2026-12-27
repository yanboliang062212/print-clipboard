export PATH=/usr/bin:/bin:/usr/sbin:/sbin
DIR=$(mktemp -d /tmp/PrintClipboard.XXXXXX)
trap 'rm -rf "$DIR"' EXIT
SETTINGS="${1:-}"
notify() { osascript -e "display notification \"$1\" with title \"打印剪贴板\"" >/dev/null 2>&1; }

if ! lpstat -d >/dev/null 2>&1; then
  notify "未找到默认打印机，请先在系统设置 → 打印机与扫描仪中添加"
  exit 0
fi

# ---------- AI 整理（本地 Ollama，全程离线不外传） ----------
AI_ON=0; AI_MODEL="gpt-oss:20b"; AI_STYLE="format"
if [ -n "$SETTINGS" ] && [ -f "$SETTINGS" ]; then
  AICFG=$(python3 - "$SETTINGS" <<'AICFG_EOF' 2>/dev/null
import json, sys, shlex
try:
    s = json.load(open(sys.argv[1]))
except Exception:
    s = {}
print('AI_ON=%d' % (1 if s.get('ai') else 0))
print('AI_MODEL=%s' % shlex.quote(str(s.get('aiModel', 'gpt-oss:20b'))))
print('AI_STYLE=%s' % shlex.quote(str(s.get('aiStyle', 'format'))))
AICFG_EOF
)
  [ -n "$AICFG" ] && eval "$AICFG"
fi

ai_format() { # $1=输入文本文件 $2=输出文本文件；成功返回 0
  python3 - "$1" "$2" "$AI_MODEL" "$AI_STYLE" <<'AI_EOF'
import json, sys, urllib.request

inp, outp, model, style = sys.argv[1:5]
try:
    text = open(inp, encoding='utf-8', errors='ignore').read().strip()
except Exception:
    sys.exit(1)
if not text or len(text) > 15000:
    sys.exit(1)

PROMPTS = {
    'layout': '你是中文排版助手。用户给你的文字内容一个字都不允许改动：禁止增删任何字词，禁止改错别字，禁止替换同义词，禁止添加或删除标题、编号、符号，禁止改动任何一个标点。你唯一被允许的操作是调整格式：重新断行与分段、在段落之间插入空行、删除多余的空行和空格、统一缩进。把被拆成多行的同一句话合并成一行，把过长的段落按语义拆成多个自然段。输出结果去掉所有空白后必须与原文逐字完全一致。只输出排版后的正文，不要任何解释、前言或结语。',
    'format': '你是中文排版助手。把用户给的原始文字整理成适合打印的规范文本：修正错别字和标点，合理分段，必要时添加小标题，标题下直接接原文内容，不要重复。严格保留原文的全部信息与含义，不得增删内容、不得改写观点。只输出整理后的正文，不要任何解释、前言或结语。',
    'polish': '你是中文文字编辑。润色用户给的文字：修正错别字、语病和标点，优化语句通顺度，保持原意与信息完整，合理分段。不得增删信息。只输出润色后的正文，不要任何解释、前言或结语。',
    'minutes': '你是会议纪要助手。把用户给的原始记录整理成规范的会议纪要：包含会议主题、讨论要点、决议事项、待办事项（如有）。只输出纪要正文，不要任何解释或结语。',
    'typo': '你是校对助手。只修正用户文字中的错别字、标点错误和明显语病，不改变句子结构，不增删任何内容，不添加标题。只输出校对后的正文，不要任何解释。',
}
sys_prompt = PROMPTS.get(style, PROMPTS['format'])
# layout 模式：只允许格式变化，输出去掉空白后必须与原文逐字一致
STRICT = (style == 'layout')


def norm(s):
    return ''.join(ch for ch in s if not ch.isspace())


def strip_fence(c):
    if c.startswith('```'):
        lines = c.split('\n')[1:]
        if lines and lines[-1].strip() == '```':
            lines = lines[:-1]
        c = '\n'.join(lines).strip()
    return c


def call(messages):
    payload = {'model': model, 'stream': False, 'messages': messages}
    if model.startswith('gpt-oss'):
        payload['reasoning_effort'] = 'low'
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    req = urllib.request.Request(
        'http://127.0.0.1:11434/api/chat',
        data=json.dumps(payload).encode('utf-8'),
        headers={'Content-Type': 'application/json'},
    )
    try:
        with opener.open(req, timeout=300) as r:
            data = json.loads(r.read().decode('utf-8'))
    except Exception:
        sys.exit(2)
    return strip_fence(((data.get('message') or {}).get('content') or '').strip())


content = call([
    {'role': 'system', 'content': sys_prompt},
    {'role': 'user', 'content': text},
])
if STRICT and norm(content) != norm(text):
    # 模型改动了文字内容：带着更严厉的约束重试一次
    content = call([
        {'role': 'system', 'content': sys_prompt},
        {'role': 'user', 'content': '注意：你上一次输出改动了文字内容。这次只允许调整换行、分段、空行与缩进，任何一个字和标点都不能增、删、改。原文如下：\n\n' + text},
    ])
    if norm(content) != norm(text):
        sys.exit(4)  # 仍不一致 → 调用方按原文打印
if not content:
    sys.exit(3)

open(outp, 'w', encoding='utf-8').write(content)
AI_EOF
}

# ---------- 排版引擎：文字/富文本 -> 整张纸 PDF ----------
text_to_pdf() { # $1=输出pdf $2=纯文本 $3=富文本RTF路径 $4=可选 noRich（强制纯文本）
  osascript - "$1" "$SETTINGS" "$2" "$3" "${4:-}" >/dev/null 2>&1 <<'APPLESCRIPT_EOF'
use framework "Foundation"
use framework "AppKit"
use framework "Quartz"
use framework "PDFKit"
use scripting additions

on run argv
	set outPath to item 1 of argv
	set settingsPath to ""
	set textOverride to ""
	set richOverride to ""
	if (count of argv) > 1 then set settingsPath to item 2 of argv
	if (count of argv) > 2 then set textOverride to item 3 of argv
	if (count of argv) > 3 then set richOverride to item 4 of argv
	set forcePlain to false
	if (count of argv) > 4 then
		if (item 5 of argv) is "noRich" then set forcePlain to true
	end if

	-- 默认排版设置
	set fontSize to 12.0
	set lineMult to 1.5
	set paraSpacing to 8.0
	set margin to 48.0
	set alignName to "justify"
	set useIndent to false
	set usePageNum to true
	set useTitle to false
	set paperName to "a4"
	set useRich to true

	if settingsPath is not "" then
		set jsonData to current application's NSData's dataWithContentsOfFile:settingsPath
		if jsonData is not missing value then
			set sj to current application's NSJSONSerialization's JSONObjectWithData:jsonData options:0 |error|:(missing value)
			if sj is not missing value then
				if (sj's objectForKey:"fontSize") is not missing value then set fontSize to (sj's objectForKey:"fontSize") as real
				if (sj's objectForKey:"lineMult") is not missing value then set lineMult to (sj's objectForKey:"lineMult") as real
				if (sj's objectForKey:"paraSpacing") is not missing value then set paraSpacing to (sj's objectForKey:"paraSpacing") as real
				if (sj's objectForKey:"margin") is not missing value then set margin to (sj's objectForKey:"margin") as real
				if (sj's objectForKey:"align") is not missing value then set alignName to (sj's objectForKey:"align") as text
				if (sj's objectForKey:"indent") is not missing value then set useIndent to (sj's objectForKey:"indent") as boolean
				if (sj's objectForKey:"pageNum") is not missing value then set usePageNum to (sj's objectForKey:"pageNum") as boolean
				if (sj's objectForKey:"title") is not missing value then set useTitle to (sj's objectForKey:"title") as boolean
				if (sj's objectForKey:"paper") is not missing value then set paperName to (sj's objectForKey:"paper") as text
				if (sj's objectForKey:"rich") is not missing value then set useRich to (sj's objectForKey:"rich") as boolean
			end if
		end if
	end if

	if forcePlain then set useRich to false

	-- 安全范围：留白 10–200 pt，行距 1.0–3.0，段间距 0–60 pt
	if margin < 10.0 then set margin to 10.0
	if margin > 200.0 then set margin to 200.0
	if lineMult < 1.0 then set lineMult to 1.0
	if lineMult > 3.0 then set lineMult to 3.0
	if paraSpacing < 0.0 then set paraSpacing to 0.0
	if paraSpacing > 60.0 then set paraSpacing to 60.0

	-- 纸张与内容区
	if paperName is "letter" then
		set paperW to 612.0
		set paperH to 792.0
	else
		set paperW to 595.0
		set paperH to 842.0
	end if
	set pageW to paperW - margin * 2.0
	set pageH to paperH - margin * 2.0
	set footerH to 0.0
	if usePageNum then set footerH to 30.0
	set contentH to pageH - footerH

	-- 段落样式（纯文本与富文本共用）
	set ps to current application's NSMutableParagraphStyle's alloc()'s init()
	ps's setLineSpacing:(fontSize * (lineMult - 1.0))
	ps's setParagraphSpacing:paraSpacing
	if alignName is "center" then
		ps's setAlignment:1
	else if alignName is "left" then
		ps's setAlignment:0
	else
		ps's setAlignment:3
	end if
	if useIndent then ps's setFirstLineHeadIndent:(fontSize * 2.0)

	-- 富文本优先（保留原文格式）
	set attrStr to missing value
	if useRich then
		set richData to missing value
		if richOverride is not "" then
			set richData to current application's NSData's dataWithContentsOfFile:richOverride
		else
			try
				set rtfRaw to (the clipboard as «class RTF »)
				set tmpRTF to (current application's NSTemporaryDirectory() as text) & "pc_clip.rtf"
				set fh to open for access POSIX file tmpRTF with write permission
				set eof fh to 0
				write rtfRaw to fh
				close access fh
				set richData to current application's NSData's dataWithContentsOfFile:tmpRTF
			end try
		end if
		if richData is not missing value and (richData's |length|()) > 0 then
			set opts to current application's NSDictionary's dictionaryWithObject:(current application's NSRTFTextDocumentType) forKey:(current application's NSDocumentTypeDocumentAttribute)
			set attrStr to current application's NSAttributedString's alloc()'s initWithData:richData options:opts documentAttributes:(missing value) |error|:(missing value)
		end if
	end if

	-- 富文本：保留加粗/斜体/颜色，但字号统一为设置值、段落套用排版设置
	if attrStr is not missing value then
		set m to attrStr's mutableCopy()
		set fm to current application's NSFontManager's sharedFontManager()
		set loc to 0
		set total to m's |length|()
		repeat while loc < total
			set res to m's attribute:(current application's NSFontAttributeName) atIndex:loc effectiveRange:(reference)
			set f to item 1 of res
			set r to item 2 of res
			if f is not missing value then
				set nf to fm's convertFont:f toSize:fontSize
				if nf is not missing value then m's addAttribute:(current application's NSFontAttributeName) value:nf range:r
			end if
			set loc to (location of r) + (|length| of r)
		end repeat
		m's addAttribute:(current application's NSParagraphStyleAttributeName) value:ps range:{location:0, |length|:total}
		set attrStr to m
	end if

	-- 纯文本：按设置排版
	if attrStr is missing value then
		set theText to textOverride
		if theText is "" then
			try
				set theText to (the clipboard as text)
			end try
		end if
		if theText is "" then error "clipboard has no text"
		set theFont to current application's NSFont's fontWithName:"PingFang SC" |size|:fontSize
		if theFont is missing value then set theFont to current application's NSFont's systemFontOfSize:fontSize
		set attrs to current application's NSDictionary's dictionaryWithObjects:{theFont, ps} forKeys:{(current application's NSFontAttributeName), (current application's NSParagraphStyleAttributeName)}
		if useTitle then
			set AppleScript's text item delimiters to linefeed
			set parts to text items of theText
			set titleText to item 1 of parts
			set bodyText to ""
			if (count of parts) > 1 then set bodyText to (items 2 thru -1 of parts) as text
			set AppleScript's text item delimiters to ""
			set titleFont to current application's NSFont's fontWithName:"PingFangSC-Semibold" |size|:(fontSize * 1.5)
			if titleFont is missing value then set titleFont to current application's NSFont's boldSystemFontOfSize:(fontSize * 1.5)
			set tps to current application's NSMutableParagraphStyle's alloc()'s init()
			tps's setAlignment:1
			tps's setParagraphSpacing:(paraSpacing * 1.5)
			set tAttrs to current application's NSDictionary's dictionaryWithObjects:{titleFont, tps} forKeys:{(current application's NSFontAttributeName), (current application's NSParagraphStyleAttributeName)}
			set mstr to current application's NSMutableAttributedString's alloc()'s initWithString:(titleText & linefeed) attributes:tAttrs
			set bodyAttr to current application's NSAttributedString's alloc()'s initWithString:bodyText attributes:attrs
			mstr's appendAttributedString:bodyAttr
			set attrStr to mstr
		else
			set attrStr to current application's NSAttributedString's alloc()'s initWithString:theText attributes:attrs
		end if
	end if

	-- 分页渲染为 PDF
	set remaining to attrStr's mutableCopy()
	set pdfDoc to current application's PDFDocument's alloc()'s init()
	repeat with i from 1 to 500
		set ts to current application's NSTextStorage's alloc()'s initWithAttributedString:remaining
		set lm to current application's NSLayoutManager's alloc()'s init()
		ts's addLayoutManager:lm
		set tc to current application's NSTextContainer's alloc()'s initWithContainerSize:(current application's NSMakeSize(pageW, contentH))
		tc's setLineFragmentPadding:0.0
		lm's addTextContainer:tc
		set gr to lm's glyphRangeForTextContainer:tc
		if (|length| of gr) is 0 then exit repeat
		set crList to lm's characterRangeForGlyphRange:gr actualGlyphRange:(reference)
		set cr to item 1 of crList
		set pageStr to remaining's attributedSubstringFromRange:cr
		-- 整张纸大小的页面，文字按边距内缩渲染
		set tv to current application's NSTextView's alloc()'s initWithFrame:(current application's NSMakeRect(0, 0, paperW, paperH))
		tv's setDrawsBackground:false
		tv's setTextContainerInset:(current application's NSMakeSize(margin, margin))
		tv's textContainer()'s setLineFragmentPadding:0.0
		tv's textContainer()'s setContainerSize:(current application's NSMakeSize(pageW, contentH))
		tv's textStorage()'s setAttributedString:pageStr
		if usePageNum then
			set footer to current application's NSTextField's labelWithString:("第 " & i & " 页")
			footer's setFont:(current application's NSFont's systemFontOfSize:9.0)
			footer's setTextColor:(current application's NSColor's grayColor())
			footer's setAlignment:1
			footer's setFrame:(current application's NSMakeRect(margin, paperH - margin - 22.0, pageW, 14.0))
			tv's addSubview:footer
		end if
		set pageData to tv's dataWithPDFInsideRect:(current application's NSMakeRect(0, 0, paperW, paperH))
		set pageDoc to current application's PDFDocument's alloc()'s initWithData:pageData
		if pageDoc is not missing value then
			set pg to pageDoc's pageAtIndex:0
			if pg is not missing value then pdfDoc's insertPage:pg atIndex:(pdfDoc's pageCount())
		end if
		set endLoc to (location of cr) + (|length| of cr)
		if endLoc >= (remaining's |length|()) then exit repeat
		set remaining to remaining's attributedSubstringFromRange:{location:endLoc, |length|:((remaining's |length|()) - endLoc)}
	end repeat
	if (pdfDoc's pageCount()) is 0 then error "no pages generated"
	pdfDoc's writeToFile:outPath
end run

APPLESCRIPT_EOF
}

# ---------- 文档转 RTF（Word/HTML，系统内置解析） ----------
doc_to_rtf() { # $1=源文件 $2=输出rtf $3=类型 doc|docx|html
  osascript - "$1" "$2" "$3" >/dev/null 2>&1 <<'CONV_EOF'
use framework "Foundation"
use framework "AppKit"
on run argv
	set src to item 1 of argv
	set dst to item 2 of argv
	set dt to item 3 of argv
	set d to current application's NSData's dataWithContentsOfFile:src
	if d is missing value then error "read fail"
	set type to current application's NSDocFormatTextDocumentType
	if dt is "docx" then set type to current application's NSOfficeOpenXMLTextDocumentType
	if dt is "html" then set type to current application's NSHTMLTextDocumentType
	set opts to current application's NSDictionary's dictionaryWithObject:type forKey:(current application's NSDocumentTypeDocumentAttribute)
	set a to current application's NSAttributedString's alloc()'s initWithData:d options:opts documentAttributes:(missing value) |error|:(missing value)
	if a is missing value then error "parse fail"
	set rtf to a's dataFromRange:{location:0, |length|:(a's |length|())} documentAttributes:(current application's NSDictionary's dictionaryWithObject:(current application's NSRTFTextDocumentType) forKey:(current application's NSDocumentTypeDocumentAttribute)) |error|:(missing value)
	if rtf is missing value then error "rtf fail"
	rtf's writeToFile:dst atomically:true
end run
CONV_EOF
}

# ---------- iWork 原生导出 PDF（Keynote/Numbers） ----------
iwork_export() { # $1=源文件 $2=输出pdf $3=应用名 Keynote|Numbers
  osascript - "$1" "$2" "$3" >/dev/null 2>&1 <<'IWORK_EOF'
on run argv
	set src to item 1 of argv
	set dst to item 2 of argv
	set appName to item 3 of argv
	with timeout of 180 seconds
		tell application appName
			set d to open (POSIX file src)
			delay 2
			export d to (POSIX file dst) as PDF
			close d saving no
		end tell
	end timeout
end run
IWORK_EOF
  [ -s "$2" ]
}

# ---------- PPTX/XLSX 文本兜底提取 ----------
pptx_text() { # $1=pptx
  python3 - "$1" <<'PPTX_EOF' 2>/dev/null
import zipfile, re, sys, html
z = zipfile.ZipFile(sys.argv[1])
names = [n for n in z.namelist() if re.match(r'ppt/slides/slide\d+\.xml$', n)]
names.sort(key=lambda n: int(re.search(r'(\d+)\.xml$', n).group(1)))
out = []
for i, n in enumerate(names, 1):
    xml = z.read(n).decode('utf-8', 'ignore')
    texts = [html.unescape(t) for t in re.findall(r'<a:t>(.*?)</a:t>', xml, re.S)]
    out.append('—— 幻灯片 %d ——\n%s' % (i, '\n'.join(texts)))
print('\n\n'.join(out))
PPTX_EOF
}
xlsx_text() { # $1=xlsx
  python3 - "$1" <<'XLSX_EOF' 2>/dev/null
import zipfile, re, sys, html
z = zipfile.ZipFile(sys.argv[1])
shared = []
if 'xl/sharedStrings.xml' in z.namelist():
    sx = z.read('xl/sharedStrings.xml').decode('utf-8', 'ignore')
    shared = [html.unescape(re.sub(r'<[^>]+>', '', m)) for m in re.findall(r'<si>(.*?)</si>', sx, re.S)]
wb = z.read('xl/workbook.xml').decode('utf-8', 'ignore')
sheets = re.findall(r'<sheet[^>]*name="([^"]*)"[^>]*r:id="([^"]*)"', wb)
rels = z.read('xl/_rels/workbook.xml.rels').decode('utf-8', 'ignore')
relmap = dict(re.findall(r'Id="([^"]*)"[^>]*Target="([^"]*)"', rels))
out = []
for name, rid in sheets:
    target = relmap.get(rid, '')
    path = 'xl/' + target.lstrip('/') if not target.startswith('xl/') else target
    if path not in z.namelist():
        continue
    xml = z.read(path).decode('utf-8', 'ignore')
    lines = ['—— 工作表：%s ——' % html.unescape(name)]
    for row in re.findall(r'<row[^>]*>(.*?)</row>', xml, re.S):
        cells = []
        for m in re.finditer(r'<c([^>]*)>(.*?)</c>', row, re.S):
            attrs, body = m.group(1), m.group(2)
            v = re.search(r'<v>(.*?)</v>', body, re.S)
            t = re.search(r'<t[^>]*>(.*?)</t>', body, re.S)
            if 't="s"' in attrs and v:
                cells.append(shared[int(v.group(1))] if int(v.group(1)) < len(shared) else '')
            elif t:
                cells.append(html.unescape(t.group(1)))
            elif v:
                cells.append(html.unescape(v.group(1)))
            else:
                cells.append('')
        lines.append('\t'.join(cells))
    out.append('\n'.join(lines))
print('\n\n'.join(out))
XLSX_EOF
}

# ---------- LibreOffice 无头转换（若已安装） ----------
soffice_pdf() { # $1=源文件 $2=输出pdf
  local SO="" c base
  for c in /Applications/LibreOffice.app/Contents/MacOS/soffice /opt/homebrew/bin/soffice /usr/local/bin/soffice; do
    [ -x "$c" ] && SO="$c" && break
  done
  [ -n "$SO" ] || return 1
  "$SO" --headless --convert-to pdf --outdir "$DIR" "$1" >/dev/null 2>&1
  base="${1##*/}"; base="${base%.*}"
  [ -s "$DIR/$base.pdf" ] && mv "$DIR/$base.pdf" "$2"
}

# ---------- 单文件分发打印 ----------
print_file() { # $1=文件路径
  local F="$1" EXT
  EXT=$(printf '%s' "${F##*.}" | tr '[:upper:]' '[:lower:]')
  case "$EXT" in
    pdf|ps|eps)
      lp -o fit-to-page "$F" >/dev/null 2>&1 ;;
    png|jpg|jpeg|tif|tiff|gif|bmp)
      lp -o fit-to-page "$F" >/dev/null 2>&1 ;;
    heic|heif|webp|avif)
      sips -s format png "$F" --out "$DIR/conv.png" >/dev/null 2>&1 && lp -o fit-to-page "$DIR/conv.png" >/dev/null 2>&1 ;;
    txt|md|markdown|log|csv|tsv|json|xml|yaml|yml|ini|cfg|conf|sh|zsh|bash|py|js|ts|swift|c|h|cpp|java|go|rs|rb|php|sql|srt|vtt)
      if [ "$AI_ON" -eq 1 ]; then
        notify "AI 正在整理 $(basename "$F")…"
        AI_RC=0
        ai_format "$F" "$DIR/ai_out.txt" || AI_RC=$?
        if [ "$AI_RC" -eq 0 ]; then
          text_to_pdf "$DIR/file.pdf" "$(cat "$DIR/ai_out.txt")" "" "noRich"
        else
          [ "$AI_RC" -eq 4 ] && notify "AI 改动了文字内容，已按原文打印"
          text_to_pdf "$DIR/file.pdf" "$(cat "$F")" ""
        fi
      else
        text_to_pdf "$DIR/file.pdf" "$(cat "$F")" ""
      fi
      [ -s "$DIR/file.pdf" ] && lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1 ;;
    html|htm)
      python3 - "$F" "$DIR/file.html" <<'HTMLFIX_EOF' >/dev/null 2>&1
import sys, pathlib
src = pathlib.Path(sys.argv[1]).read_bytes()
try:
    txt = src.decode('utf-8')
    utf8 = True
except UnicodeDecodeError:
    utf8 = False
if utf8 and b'charset' not in src[:2048].lower():
    pathlib.Path(sys.argv[2]).write_text('<meta charset="utf-8">\n' + txt, encoding='utf-8')
else:
    pathlib.Path(sys.argv[2]).write_bytes(src)
HTMLFIX_EOF
      textutil -convert rtf "$DIR/file.html" -output "$DIR/file.rtf" >/dev/null 2>&1 && text_to_pdf "$DIR/file.pdf" "" "$DIR/file.rtf" && [ -s "$DIR/file.pdf" ] && lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1 ;;
    rtf)
      text_to_pdf "$DIR/file.pdf" "" "$F" && [ -s "$DIR/file.pdf" ] && lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1 ;;
    rtfd)
      textutil -convert rtf "$F" -output "$DIR/file.rtf" >/dev/null 2>&1 && text_to_pdf "$DIR/file.pdf" "" "$DIR/file.rtf" && [ -s "$DIR/file.pdf" ] && lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1 ;;
    doc|docx)
      doc_to_rtf "$F" "$DIR/file.rtf" "$EXT" && text_to_pdf "$DIR/file.pdf" "" "$DIR/file.rtf" && [ -s "$DIR/file.pdf" ] && lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1 ;;
    ppt|pptx)
      if iwork_export "$F" "$DIR/file.pdf" "Keynote"; then
        lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1
      elif soffice_pdf "$F" "$DIR/file.pdf"; then
        lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1
      else
        local T; T=$(pptx_text "$F")
        [ -n "$T" ] && text_to_pdf "$DIR/file.pdf" "$T" "" && [ -s "$DIR/file.pdf" ] && lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1
      fi ;;
    xls|xlsx)
      if iwork_export "$F" "$DIR/file.pdf" "Numbers"; then
        lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1
      elif soffice_pdf "$F" "$DIR/file.pdf"; then
        lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1
      else
        local T; T=$(xlsx_text "$F")
        [ -n "$T" ] && text_to_pdf "$DIR/file.pdf" "$T" "" && [ -s "$DIR/file.pdf" ] && lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1
      fi ;;
    keynote)
      { iwork_export "$F" "$DIR/file.pdf" "Keynote" || soffice_pdf "$F" "$DIR/file.pdf"; } && lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1 ;;
    numbers)
      { iwork_export "$F" "$DIR/file.pdf" "Numbers" || soffice_pdf "$F" "$DIR/file.pdf"; } && lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1 ;;
    pages)
      soffice_pdf "$F" "$DIR/file.pdf" && lp -o fit-to-page "$DIR/file.pdf" >/dev/null 2>&1 ;;
    *)
      lp -o fit-to-page "$F" >/dev/null 2>&1 ;;
  esac
}

# ---------- 剪贴板文件（Finder 中复制文件）优先 ----------
FILES=$(osascript 2>/dev/null <<'FILELIST_EOF'
use framework "Foundation"
use framework "AppKit"
set pb to current application's NSPasteboard's generalPasteboard()
set opts to current application's NSDictionary's dictionaryWithObject:(current application's NSNumber's numberWithBool:true) forKey:(current application's NSPasteboardURLReadingFileURLsOnlyKey)
set urls to pb's readObjectsForClasses:{current application's NSURL} options:opts
if urls is missing value then return ""
set out to {}
repeat with u in urls
	try
		if (u's isFileURL()) as boolean then set end of out to (u's |path|()) as text
	end try
end repeat
set AppleScript's text item delimiters to linefeed
return out as text
FILELIST_EOF
)
if [ -n "$FILES" ]; then
  OKC=0; FAILLIST=""
  while IFS= read -r F; do
    [ -n "$F" ] || continue
    if [ -f "$F" ] && print_file "$F"; then
      OKC=$((OKC+1))
    else
      FAILLIST="$FAILLIST $(basename "$F")"
    fi
  done <<< "$FILES"
  if [ "$OKC" -gt 0 ] && [ -z "$FAILLIST" ]; then
    notify "已发送 $OKC 个文件到默认打印机"
  elif [ "$OKC" -gt 0 ]; then
    notify "已打印 $OKC 个文件；不支持:$FAILLIST"
  else
    notify "无法打印:$FAILLIST（格式不支持或文件不存在）"
  fi
  exit 0
fi

# ---------- 剪贴板图片 ----------
INFO=$(osascript -e 'clipboard info' 2>/dev/null)
DONE=0
if printf '%s' "$INFO" | grep -qE 'PNGf|TIFF|JPEG|GIFf'; then
  if osascript -e 'set d to (the clipboard as «class PNGf»)' -e "set f to open for access POSIX file \"$DIR/clip.png\" with write permission" -e 'write d to f' -e 'close access f' >/dev/null 2>&1; then
    lp -o fit-to-page "$DIR/clip.png" >/dev/null 2>&1 && DONE=1
  fi
  if [ "$DONE" -eq 0 ]; then
    if osascript -e 'set d to (the clipboard as TIFF picture)' -e "set f to open for access POSIX file \"$DIR/clip.tiff\" with write permission" -e 'write d to f' -e 'close access f' >/dev/null 2>&1; then
      lp -o fit-to-page "$DIR/clip.tiff" >/dev/null 2>&1 && DONE=1
    fi
  fi
fi

# ---------- 剪贴板文字（可选 AI 整理） ----------
AI_USED=0
if [ "$DONE" -eq 0 ]; then
  if [ "$AI_ON" -eq 1 ]; then
    PLAIN=$(osascript -e 'the clipboard as text' 2>/dev/null)
    if [ -n "$PLAIN" ]; then
      notify "AI 正在整理文本，请稍候…"
      printf '%s' "$PLAIN" > "$DIR/ai_in.txt"
      AI_RC=0
      ai_format "$DIR/ai_in.txt" "$DIR/ai_out.txt" || AI_RC=$?
      if [ "$AI_RC" -eq 0 ]; then
        text_to_pdf "$DIR/clip.pdf" "$(cat "$DIR/ai_out.txt")" "" "noRich"
        AI_USED=1
      else
        if [ "$AI_RC" -eq 4 ]; then
          notify "AI 改动了文字内容，已按原文打印"
        else
          notify "AI 整理失败，已按原文打印"
        fi
        text_to_pdf "$DIR/clip.pdf" "" ""
      fi
    else
      text_to_pdf "$DIR/clip.pdf" "" ""
    fi
  else
    text_to_pdf "$DIR/clip.pdf" "" ""
  fi
  if [ -s "$DIR/clip.pdf" ]; then
    lp -o fit-to-page "$DIR/clip.pdf" >/dev/null 2>&1 && DONE=1
  fi
fi
if [ "$DONE" -eq 1 ]; then
  if [ "$AI_USED" -eq 1 ]; then
    notify "已发送到默认打印机（AI 已整理）"
  else
    notify "已发送到默认打印机"
  fi
else
  notify "剪贴板中没有可打印的文字或图片"
fi