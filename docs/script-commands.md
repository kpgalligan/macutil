# Script Commands

In Cut and Run, open Settings → General → Script Commands and choose one folder. Trust every script in that folder and everyone who can write to it. Scripts run with your permissions and inherit the app’s GUI environment, including its PATH. Other processes may be able to see the argument.

Save this example as `Greet.sh` in the folder.

```sh
printf 'Hello, %s!\n' "$1"
```

Cut and Run discovers readable, visible, regular files ending in lowercase `.sh` directly inside the folder. It skips symlinks and subfolders. The list refreshes when you choose the folder and each time you open the launcher. Clear removes the folder preference and script results.

Search for **Greet** or open **Script Commands** to browse. Press Return to open the script. Enter `Ada Lovelace` and press Return again to run it, or choose **Run Script** from the action menu. The result is `Hello, Ada Lovelace!`. Searching and opening a script only prepare it for Run.

`/bin/sh` reads the file directly, so it needs no executable bit. The working directory is the chosen folder. The entire field becomes one argument, including spaces and shell characters. Leaving the field blank passes one empty string. Use `"$1"` to keep the argument together inside the script.

The launcher shows combined standard output and standard error, up to the first 65,536 bytes, with the exit status. Press Esc to cancel a running script. Escape and the 30-second timeout stop the script’s process group. Standard input is closed to interaction. Interactive jobs, background tasks and jobs that leave the group are unsupported.
