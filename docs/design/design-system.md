# Interface conventions for 1.2

Use the [design tokens](../../DESIGN.md) and [current screenshots](../store/screenshots/en) when reviewing changes. The SwiftUI components under Clenvra/Shared define the implementation.

## Navigation

MainWindow owns the header, sidebar and page container. AppSection maps tools to groups. Keep icon centers constant with the sidebar open and closed. Back returns to the previous screen. Home opens the group. Overview exposes Activity and Settings. About sits at the bottom of the sidebar.

GroupIntroduction presents related tools. WorkspaceIntroduction aligns the title, examples, illustration and primary action. Keep gaps between rows constant. Check Overview at the minimum supported window size.

## Scanning and review

Use ScanProgressPage for progress. The outer marks track known progress while the inner ring signals ongoing work. Keep operations in their sessions when switching pages. OperationFeedback handles completion and failure notices.

Use WorkspaceTable for tabular results. Keep selection independent from row focus. Align checkboxes, disclosure controls and content through TableRowLayout. Respect the available width when the inspector opens. Use the shared rounded footer for selection and action controls.

WorkspaceScrolling shows a slim vertical thumb on overflow. Keep the drag target wider than the visual control. Reserve space for trailing values and keep the header separate. Test both ends of the track.

## Accessibility and recovery

Verify keyboard navigation, VoiceOver labels, contrast in both appearances, Reduce Motion and Arabic right-to-left layouts. Pair status color with text. Distinguish Trash from permanent deletion. Use brief warnings about the actual consequence, especially for browser sessions, virtual machines and tool commands.
