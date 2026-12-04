# Claude Code → Harbor

1. In Harbor: Settings › Extensions › **Claude Code Status** → turn it on and allow
   "Receive local events on socket “claude”".
2. Copy `harbor-hook.sh` to `~/.claude/harbor-hook.sh` and `chmod +x` it
   (or press **Save Hook Script** in the extension's settings, which saves it next to the socket).
3. Merge `settings.snippet.json` into `~/.claude/settings.json` (or press **Copy Hooks JSON**).
4. Start a new Claude Code session. Add the **Claude Sessions** widget from the widget gallery.

Test without Claude:

```sh
echo '{"session_id":"demo","cwd":"'$PWD'","hook_event_name":"Notification","notification_type":"permission_prompt","message":"Claude needs your permission"}' \
  | ~/.claude/harbor-hook.sh
```
