# Launcher settings

## Launch at login

Open Cut and Run Settings and choose General. Turn on Launch at login to ask macOS to start the app when you sign in. If approval is pending, choose Open Login Items and allow Cut and Run in System Settings. Return to Settings to see the updated status. Turn the switch off to unregister, or choose Unregister while approval is pending. If macOS cannot find the app, reinstall it and check Login Items again.

## Back up and restore

In Settings > General > Launcher backup, choose Export JSON and save the file outside the Cut and Run support folder. Keep it private. The plain text file can contain local paths, search URLs and tokens in Quicklinks.

The version 1 backup includes aliases and explicit clears, favorites, fallback order, hidden results, Quicklinks and shortcut overrides for the launcher, commands, layouts and apps. It includes removed shortcuts and reservations for unavailable apps. The receiving Mac supplies the default layout shortcut setting and keyboard labels. A physical key can type a different character on another keyboard.

Login registration, feature switches, permissions, monitored folders, clipboard data, AI settings and keys, and usage history stay local. Use Settings > Snippets for separate JSON export and reviewed import of snippets. Snippet exports also contain plain text.

Choose Review Backup and select a trusted JSON file up to 5 MiB. Check destinations, fallback order, shortcut assignments and removals. A shortcut can run a system command such as Sleep Mac. If Search the Web comes first, pressing Return on unmatched input with no earlier result sends it to Google.

Restore replaces the entire set of launcher preferences and shortcut overrides. Omitted shortcuts inherit their defaults. Cancel or close Settings to discard the review. Export your current setup first if you want to return to it later.

Invalid files, refused shortcut registrations and failed launcher writes leave the previous setup active. Check the reported problem and review the file again. If launcher.json failed to load, recover a readable copy and restart Cut and Run. The launcher file and shortcut defaults are saved separately. After an unexpected shutdown during restore, check both Launcher and Shortcuts and restore your backup again if needed.

## Search preferences

In Settings > Launcher, choose Hide beside an app or command to remove it from root matches, alias results, favorites, suggestions and fallbacks. Choose Show in Hidden results to bring it back, even if the app is currently missing. Pins, aliases, fallback positions and shortcuts are retained. Dedicated screens, menu items and direct shortcuts remain available. Check the fallback order after hiding commands, especially if Search the Web moves to the top.

Choose the same matching app, command or static Quicklink twice for a short search such as `te` to move it ahead of other ordinary matches for that search. A different choice starts a new streak. Exact aliases and direct routes still take priority. The launcher learns only from ordinary title searches of 2–12 letters after trimming and folding case and accents. It stores up to 256 local SHA-256 digests alongside result IDs, counts and dates in usage.json. Short searches can be guessed from their digests. Template searches record only the Quicklink ID and usage information. Files, URLs, fallback actions and secondary actions do not train ranking.

Choose Reset Ranking in Launcher and confirm to clear recent suggestions, launch counts and learned choices. The current search updates immediately and keeps an explicitly selected result if it still appears.
