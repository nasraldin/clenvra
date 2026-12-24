---
name: Clenvra for Mac
description: Native storage inspection and cleanup with aligned measurements and explicit review.
colors:
  instrument: "rgb(2% 39% 61%)"
  instrument-dark: "rgb(32% 79% 98%)"
typography:
  title: {fontFamily: system-ui, fontWeight: 700}
  row: {fontFamily: system-ui, fontWeight: 500}
  body: {fontFamily: system-ui, fontWeight: 400}
  sidebar-symbol: {fontFamily: "SF Symbols", fontSize: "15pt", fontWeight: 500}
  review-symbol: {fontFamily: "SF Symbols", fontSize: "16pt", fontWeight: 500}
rounded:
  row: "8pt"
  tile: "11pt"
  group: "14pt"
spacing:
  small: "8pt"
  row-inset: "10pt"
  column: "12pt"
  group-inset: "16pt"
  section: "24pt"
components:
  button-primary: {backgroundColor: "{colors.instrument}"}
  search: {width: "220pt"}
  compact-navigation: {width: "44pt", height: "38pt", rounded: "{rounded.tile}"}
  review-row: {typography: "{typography.row}", rounded: "{rounded.row}"}
  scan-group: {rounded: "{rounded.group}", padding: "4pt 16pt"}
  capacity: {height: "20pt"}
---
# Design System: Clenvra for Mac

## Overview

**Creative North Star: "The storage instrument"**

Clenvra makes disk measurements easy to compare. A proportional scale shows where the space goes. Rows put names on the leading edge and quantities and status on the trailing edge.

A scan starts with a description and a clear action. Completed rows open the relevant review page. Selection totals change in place so people can see the impact of a choice before confirming it.

**Key Characteristics:**
- Aligned values with tabular digits
- Native controls and hierarchical SF Symbols
- Mirrored layout for Arabic

## Colors

Use the adaptive `Color.instrument` for used capacity, primary actions and scan symbols. Ocean blue turns light cyan in dark appearance. Keep native selection, label, background and separator colors adaptive. System orange identifies estimated purgeable space. Green with a checkmark signals completion.

**The Measurement Rule.** Pair each capacity segment with a labeled value. Calculate displayed free space separately from purgeable estimates.

## Typography

Use SwiftUI text styles so macOS chooses the system face, script and metrics. Use bold title for scan prompts, bold title2 for section headings, medium body for scan rows and callout for supporting text. Keep byte counts in the system face with monospaced digits.

## Layout

The split view reserves 220–320 pt for named navigation or 100 pt for the compact rail. Keep at least 780 pt for the detail column. The trailing inspector normally takes 280 pt inside that column. Place related pages in a labeled segmented picker below the toolbar.

**The Reading Direction Rule.** Mirror navigation, measurements and row alignment in Arabic. Keep filesystem paths left to right and truncate them in the middle.

## Elevation & Depth

Use system materials for the sidebar and toolbar. Distinguish groups with tonal fills and fine dividers. Rows use a primary-color wash on hover (6%) and press (11%). macOS supplies focus rings and window shadows.

## Shapes

Clip capacity tracks to half their height. Use the row radius for hover feedback, the tile radius for compact navigation and the group radius around related scan rows.

## Components

- **Actions and search.** Use a large bordered prominent button for the initial scan. Keep system disabled states. The search button opens a native search field with keyboard focus.
- **Navigation.** Reuse the destination symbol from AppSection. Compact buttons retain names through help and accessibility labels.
- **Review rows.** Center a medium symbol in a 24 pt column. Align dividers with the text. Show a chevron when the row opens a result.
- **Capacity.** The featured bar marks each percent with a short tick and each tenth with a full division. The compact bar omits ticks.
- **Motion.** Ease state feedback out over 160 ms. Use smooth transitions for group expansion (200 ms) and panel changes (220 ms). Honor Reduce Motion.

## Do's and Don'ts

### Do
- **Do** keep scan progress, completion and selection visible in context.
- **Do** pair status colors with text or symbols.

### Don't
- **Don't** count purgeable bytes twice.
- **Don't** hide the selected destination when the sidebar collapses to icons.
