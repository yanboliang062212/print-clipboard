export PATH=/usr/bin:/bin:/usr/sbin:/sbin
DIR=$(mktemp -d /tmp/PrintClipboard.XXXXXX)
trap 'rm -rf "$DIR"' EXIT
SETTINGS="${1:-}"
notify() { osascript -e "display notification \"$1\" with title \"打印剪贴板\"" >/dev/null 2>&1; }

if ! lpstat -d >/dev/null 2>&1; then
  notify "未找到默认打印机，请先在系统设置 → 打印机与扫描仪中添加"
  exit 0
fi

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
if [ "$DONE" -eq 0 ]; then
  if osascript - "$DIR/clip.pdf" "$SETTINGS" >/dev/null 2>&1 <<'APPLESCRIPT_EOF'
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
  then
    if [ -s "$DIR/clip.pdf" ]; then
      lp -o fit-to-page "$DIR/clip.pdf" >/dev/null 2>&1 && DONE=1
    fi
  fi
fi
if [ "$DONE" -eq 1 ]; then
  notify "已发送到默认打印机"
else
  notify "剪贴板中没有可打印的文字或图片"
fi