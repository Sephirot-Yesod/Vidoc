# Tests for cloud render service removed in local-first architecture.
# Video/audio/subtitle rendering now happens locally on the macOS client
# using AVFoundation (AVMutableComposition + AVAssetExportSession).
#
# The SRT generation logic has been ported to Swift in LocalRenderService.swift.
# These tests are no longer applicable to the backend.
