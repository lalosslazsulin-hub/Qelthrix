let colorGenerator = QelthrixFileColorGenerator()

// 1. Assign random colors grouped by file extension (e.g., all .swift files match)
let swiftDot = colorGenerator.color(for: "Sources/App.swift", groupByExtension: true)
let metalDot = colorGenerator.color(for: "Shaders/Nodes.metal", groupByExtension: true)

// Pass to Metal instance buffer:
// instanceData.color = swiftDot.simd4

// Or pass packed UInt32 hex to C struct:
// cNode.color_rgba = swiftDot.rgbaHex

// 2. Assign a completely unique random color to every individual file dot
let uniqueDot = colorGenerator.color(for: "README.md", groupByExtension: false)

// 3. Re-roll all colors when restarting a visualization
colorGenerator.randomizePalette()
