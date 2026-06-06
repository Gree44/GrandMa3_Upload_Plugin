# AudioImport – grandMA3 Plugin

Searches a folder for audio files and copies the selected file into the grandMA3 sounds library. Replaces the manual copy workflow.

## Install

1. Copy `AudioImport.lua` to `gma3_library/datapools/plugins/AudioImport/`
2. In the **Plugins Pool**, create a new plugin and set its component's `FilePath` to `AudioImport`, `FileName` to `AudioImport.lua`
3. Tap the plugin to run

## Usage

| Step | What happens |
|---|---|
| **First run** | Popup asks for the folder path to search |
| **Search** | Popup asks for a filename filter (empty = show all) |
| **Chooser** | Radio list of matching files, 25 per page — Next/Prev Page, New Search, Change Folder |
| **Import** | Selected file is copied to the grandMA3 sounds folder. Confirms before overwrite |

Search folder is saved between runs. Supported formats: `wav mp3 ogg`

The plugin automatically finds the correct grandMA3 sounds folder to copy files into (the path includes the software version number and differs by OS), so you don't have to locate it manually.

## Requirements

grandMA3 v2.x — no external dependencies
