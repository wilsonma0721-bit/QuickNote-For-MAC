import AppKit

enum Tools {
    private static func label(_ hans: String, _ hant: String, _ en: String, _ ja: String, _ ko: String) -> String {
        switch L10n.shared.current {
        case .zhHans: return hans
        case .zhHant: return hant
        case .en: return en
        case .ja: return ja
        case .ko: return ko
        }
    }

    static var editorTools: String { label("编辑与预览", "編輯與預覽", "Editing & Preview", "編集とプレビュー", "편집 및 미리보기") }
    static var workspaces: String { label("工作区", "工作區", "Workspaces", "ワークスペース", "작업 공간") }
    static var newWorkspace: String { label("新建空白工作区", "新增空白工作區", "New Workspace", "新規ワークスペース", "새 작업 공간") }
    static var saveWorkspace: String { label("另存当前工作区", "另存目前工作區", "Save Workspace As", "別名で保存", "다른 이름으로 저장") }
    static var saveSelected: String { label("选中项另存为工作区", "選取項目另存為工作區", "Save Selection as Workspace", "選択項目を別名で保存", "선택 항목 저장") }
    static var archiveSelection: String { label("打包便签和选中项", "打包便箋與選取項目", "ZIP Note & Selection", "メモと選択項目を圧縮", "메모와 선택 항목 압축") }
    static var archiveAll: String { label("打包便签和整个工作区", "打包便箋與整個工作區", "ZIP Note & Entire Workspace", "メモと全項目を圧縮", "메모와 작업 공간 전체 압축") }
    static var create: String { label("创建", "建立", "Create", "作成", "생성") }
    static var windowOptions: String { label("窗口与隐私", "視窗與隱私", "Window & Privacy", "ウインドウとプライバシー", "윈도우 및 개인정보") }
    static var snap: String { label("边缘吸附", "邊緣吸附", "Snap to Screen Edges", "画面端に吸着", "화면 가장자리에 맞춤") }
    static var autoHide: String { label("贴边自动隐藏", "貼邊自動隱藏", "Auto-hide at Edge", "画面端で自動的に隠す", "가장자리에서 자동 숨김") }
    static var follow: String { label("跟随鼠标所在屏幕", "跟隨滑鼠所在螢幕", "Show on Pointer’s Display", "ポインタの画面に表示", "포인터 화면에서 표시") }
    static var through: String { label("鼠标穿透", "滑鼠穿透", "Click Through", "クリックを透過", "클릭 통과") }
    static var privacy: String { label("隐私模式", "隱私模式", "Privacy Mode", "プライバシーモード", "개인정보 보호") }
    static var reveal: String { label("显示内容", "顯示內容", "Reveal Note", "内容を表示", "내용 표시") }
    static var larger: String { label("增大字号", "放大字級", "Larger Text", "文字を大きく", "글자 크게") }
    static var smaller: String { label("减小字号", "縮小字級", "Smaller Text", "文字を小さく", "글자 작게") }
    static var resetText: String { label("恢复默认字号", "恢復預設字級", "Reset Text Size", "文字サイズを戻す", "글자 크기 재설정") }
    static var clipboard: String { label("剪贴板历史", "剪貼簿記錄", "Clipboard History", "クリップボード履歴", "클립보드 기록") }
    static var remember: String { label("临时记录复制内容", "暫存複製內容", "Remember Copies in Memory", "コピー内容を一時保存", "복사 내용 임시 보관") }
    static var stats: String { label("字数统计", "字數統計", "Text Statistics", "文字数", "글자 수") }
    static var counts: String { label("汉字 / 英文单词 / 字符 / 行", "漢字 / 英文單字 / 字元 / 行", "Han characters / English words / Characters / Lines", "漢字 / 英単語 / 文字 / 行", "한자 / 영어 단어 / 문자 / 줄") }
    static var typeset: String { label("完整文档排版", "完整文件排版", "Use XeLaTeX for Documents", "文書に XeLaTeX を使用", "문서에 XeLaTeX 사용") }
    static var compiling: String { label("正在排版…", "正在排版…", "Typesetting with XeLaTeX…", "XeLaTeX で組版中…", "XeLaTeX 조판 중…") }
    static var simplified: String { label("完整排版不可用，显示简化预览", "完整排版無法使用，顯示簡化預覽", "XeLaTeX unavailable · Simplified preview", "XeLaTeX 使用不可・簡易プレビュー", "XeLaTeX 사용 불가 · 간단한 미리보기") }
    static var split: String { label("实时分屏预览", "即時分割預覽", "Live Split Preview", "ライブ分割プレビュー", "실시간 분할 미리보기") }
    static var formulaPNG: String { label("复制公式为透明 PNG", "複製公式為透明 PNG", "Copy Formula as Transparent PNG", "数式を透過PNGでコピー", "수식을 투명 PNG로 복사") }
    static var snippets: String { label("公式补全", "公式補全", "Math Templates", "数式補完", "수식 자동 완성") }
    static var calculate: String { label("行内计算", "行內計算", "Inline Calculator", "行内計算", "인라인 계산") }
    static var highlight: String { label("代码高亮", "程式碼醒目提示", "Syntax Highlighting", "構文の色分け", "구문 강조") }
}

private final class ToolCommand: NSMenuItem {
    private let performAction: () -> Void
    init(_ name: String, action: @escaping () -> Void) {
        performAction = action
        super.init(title: name, action: #selector(run), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { performAction() }
}

extension NSMenu {
    @discardableResult func command(_ name: String, checked: Bool = false, action: @escaping () -> Void) -> NSMenuItem {
        let item = ToolCommand(name, action: action)
        item.state = checked ? .on : .off
        addItem(item)
        return item
    }

    func group(_ name: String, _ child: NSMenu) {
        addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = child
    }
}
