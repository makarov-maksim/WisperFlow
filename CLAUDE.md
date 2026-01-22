# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

WisperFlow is a native macOS application built with SwiftUI. The project uses Xcode as its build system with Swift 5.0.

## Build Commands

```bash
# Build for Debug
xcodebuild -project WisperFlow.xcodeproj -scheme WisperFlow -configuration Debug

# Build for Release
xcodebuild -project WisperFlow.xcodeproj -scheme WisperFlow -configuration Release

# Clean build
xcodebuild -project WisperFlow.xcodeproj -scheme WisperFlow clean

# Run tests (when added)
xcodebuild -project WisperFlow.xcodeproj -scheme WisperFlow test
```

Alternatively, open `WisperFlow.xcodeproj` in Xcode for GUI-based development.

## Architecture

- **Entry Point**: `WisperFlow/WisperFlowApp.swift` - Uses `@main` macro with a single WindowGroup
- **Main UI**: `WisperFlow/ContentView.swift` - Primary SwiftUI view
- **Assets**: `WisperFlow/Assets.xcassets/` - App icons, accent colors, and image assets

## Build Configuration

- **Deployment Target**: macOS 26.2
- **App Sandbox**: Enabled
- **Code Signing**: Automatic
- **SwiftUI Previews**: Enabled
