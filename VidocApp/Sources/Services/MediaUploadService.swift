// MediaUploadService is no longer needed in the local-first architecture.
// Video files are stored locally in the .vidoc project bundle.
// Only extracted audio is uploaded to the backend for ASR transcription,
// which is handled directly by APIClient.transcribeAudio().
//
// This file is kept as a stub to avoid breaking any remaining references.
// It can be safely deleted once all references are removed.

import Foundation
