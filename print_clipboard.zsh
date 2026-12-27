export PATH=/usr/bin:/bin:/usr/sbin:/sbin
DIR=$(mktemp -d /tmp/PrintClipboard.XXXXXX)
trap 'rm -rf "$DIR"' EXIT
notify() { osascript -e "display notification \"$1\" with title \"打印剪贴板\"" >/dev/null 2>&1; }

if ! lpstat -d >/dev/null 2>&1; then
  notify "未找到默认打印机，请先在系统设置 → 打印机与扫描仪中添加"
  exit 0
fi

INFO=$(osascript -e 'clipboard info' 2>/dev/null)
DONE=0
if printf '%s' "$INFO" | grep -qE 'PNGf|TIFF|JPEG|GIFf'; then
  if osascript -e 'set d to (the clipboard as «class PNGf»)' -e "set f to open for access POSIX file \"$DIR/clip.png\" with write permission" -e 'write d to f' -e 'close access f' >/dev/null 2>&1; then
    lp "$DIR/clip.png" >/dev/null 2>&1 && DONE=1
  fi
  if [ "$DONE" -eq 0 ]; then
    if osascript -e 'set d to (the clipboard as TIFF picture)' -e "set f to open for access POSIX file \"$DIR/clip.tiff\" with write permission" -e 'write d to f' -e 'close access f' >/dev/null 2>&1; then
      lp "$DIR/clip.tiff" >/dev/null 2>&1 && DONE=1
    fi
  fi
fi
if [ "$DONE" -eq 0 ]; then
  if osascript - "$DIR/clip.pdf" >/dev/null 2>&1 <<'APPLESCRIPT_EOF'
use framework "Foundation"
use framework "AppKit"
use framework "Quartz"
use framework "PDFKit"
use scripting additions

on run argv
	set outPath to item 1 of argv
	set theText to ""
	if (count of argv) > 1 then
		set theText to item 2 of argv
	else
		try
			set theText to (the clipboard as text)
		end try
	end if
	if theText is "" then error "clipboard has no text"
	set theFont to current application's NSFont's fontWithName:"PingFang SC" |size|:12.0
	if theFont is missing value then set theFont to current application's NSFont's systemFontOfSize:12.0
	set attrs to current application's NSDictionary's dictionaryWithObject:theFont forKey:(current application's NSFontAttributeName)
	set attrStr to current application's NSAttributedString's alloc()'s initWithString:theText attributes:attrs
	set remaining to attrStr's mutableCopy()
	set pageW to 499.0
	set pageH to 746.0
	set pdfDoc to current application's PDFDocument's alloc()'s init()
	repeat with i from 1 to 500
		set ts to current application's NSTextStorage's alloc()'s initWithAttributedString:remaining
		set lm to current application's NSLayoutManager's alloc()'s init()
		ts's addLayoutManager:lm
		set tc to current application's NSTextContainer's alloc()'s initWithContainerSize:(current application's NSMakeSize(pageW, pageH))
		tc's setLineFragmentPadding:0.0
		lm's addTextContainer:tc
		set gr to lm's glyphRangeForTextContainer:tc
		if (|length| of gr) is 0 then exit repeat
		set crList to lm's characterRangeForGlyphRange:gr actualGlyphRange:(reference)
		set cr to item 1 of crList
		set pageStr to remaining's attributedSubstringFromRange:cr
		set tv to current application's NSTextView's alloc()'s initWithFrame:(current application's NSMakeRect(0, 0, pageW, pageH))
		tv's setDrawsBackground:false
		tv's setTextContainerInset:(current application's NSMakeSize(0, 0))
		tv's textContainer()'s setLineFragmentPadding:0.0
		tv's textStorage()'s setAttributedString:pageStr
		set pageData to tv's dataWithPDFInsideRect:(current application's NSMakeRect(0, 0, pageW, pageH))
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
      lp "$DIR/clip.pdf" >/dev/null 2>&1 && DONE=1
    fi
  fi
fi
if [ "$DONE" -eq 1 ]; then
  notify "已发送到默认打印机"
else
  notify "剪贴板中没有可打印的文字或图片"
fi
