# Plugins

A plugin is a folder in `~/.config/sift/plugins` with a `plugin.json`. Sift runs the program named there, and shows the JSON it prints. Any language works.

Plugins are off until you turn on **Allow plugins** in Sift's settings. The settings also show which plugins Sift found, and mistakes in their `plugin.json`. You can remove them there too.

## Example

`~/.config/sift/plugins/hello/plugin.json`:

```json
{
  "name": "Hello",
  "commands": [
    { "id": "greet", "name": "Greet", "symbol": "hand.wave", "run": ["sh", "greet.sh"] }
  ]
}
```

`~/.config/sift/plugins/hello/greet.sh`:

```sh
cat <<'JSON'
{
  "view": {
    "type": "list",
    "sections": [{
      "title": "People",
      "items": [{
        "id": "ada",
        "lines": [
          { "left": [{ "text": "Ada Lovelace" }] },
          { "left": [{ "icon": "checkmark.circle.fill", "text": "Here", "color": "green" }], "right": [{ "tag": "London" }] }
        ],
        "actions": [
          { "title": "Copy Name", "copy": { "text": "Ada Lovelace" } },
          { "title": "Open Article", "shortcut": "cmd+o", "open": "https://en.wikipedia.org/wiki/Ada_Lovelace" }
        ]
      }]
    }]
  }
}
JSON
```

Search for `greet` or `hello`.

## plugin.json

| Key | Meaning |
|---|---|
| `name` | Shown below the commands, and finds them too |
| `commands[].id` | Unique within the plugin |
| `commands[].name` | What to search for |
| `commands[].symbol` | Optional name of an [SF Symbol](https://developer.apple.com/sf-symbols/) |
| `commands[].run` | The program and its arguments |

## How Sift runs a plugin

- In the plugin's folder, with the `PATH` of your shell.
- `SIFT_DATA` holds the path of a folder where the plugin can keep data.
- Standard input holds `{"values": {…}}`, with what the user entered if they submitted a form.
- If it fails, Sift shows the last line of standard error.
- Sift ends it after 60 seconds, or when the user leaves while a page loads. Actions the user started may finish.
- It doesn't get the access macOS gave Sift, such as Full Disk Access.

## Share a plugin

Put the plugin in a Git repository of its own, with `plugin.json` at the top level. Others then paste the address under **Add from Git** in Sift's settings. `https` and `ssh` addresses work, and so do paths on the same Mac.

- The folder gets the name of the repository. Sift uses the default branch.
- Sift only downloads the repository. It doesn't install packages, run a build, or load submodules, so include everything the plugin needs.
- To publish an update, push to that branch. Users get it when they check for updates and agree to the changes. Don't rewrite commits you have pushed, or they have to add the plugin again.
- Keep data in `SIFT_DATA`, not in the plugin's folder. Sift doesn't update a plugin if that would overwrite changed files.

You can also clone a repository into the plugin folder yourself. Updates work the same way.

## What to print

One JSON object. Everything in it is optional.

| Key | Meaning |
|---|---|
| `view` | A list, form, or text to show |
| `message` | `{"text": "Merged", "style": "success"}`, or `failure` |
| `copy` | `{"text": "…", "html": "…"}` for the clipboard. `html` is optional |

After an action, a `view` opens as a new page. Without one, the current page loads again, unless the action copied something. A submitted form closes, unless the message is a failure.

To reload a page, Sift runs the call that opened it again: with <kbd>⌘</kbd> <kbd>R</kbd>, after `refresh`, and when the user comes back to it. It never does that for a page that a form or an action with `confirm` opened, so nothing starts twice. Give other actions a `confirm` too if repeating them would do harm.

### List

| Key | Meaning |
|---|---|
| `type` | `"list"` |
| `sections[].title` | Optional |
| `sections[].items` | See below |
| `title`, `placeholder`, `emptyText` | Optional texts |
| `refresh` | Optional seconds until it loads again, at least 1 |

An item has an `id`, `lines`, and optional `actions` and `keywords`. Each line has parts on the `left`, the `right`, or both. A part can have a `text`, an `icon` (SF Symbol), and a `tag` (text on a colored background) in one `color`: `primary`, `secondary`, `red`, `orange`, `yellow`, `green`, `blue`, or `purple`.

Typing filters by everything the lines show, and by the `keywords`.

### Text

`type` is `"text"`, with a `text` and an optional `title`, `actions`, and `refresh`. Good for logs: if the text grows, Sift stays at the end.

### Form

| Key | Meaning |
|---|---|
| `type` | `"form"` |
| `title` | Optional |
| `fields` | Each has an `id`, a `type`, and an optional `title`, `help`, `placeholder`, and `value` |
| `submit` | `{"title": "Start", "run": ["start"]}` |

| Field type | Value |
|---|---|
| `text`, `multiline`, `password` | Text |
| `checkbox` | `true` or `false` |
| `choice` | One of `choices`. With `"allowsOther": true` the user can also type something else |
| `note` | None, only shows its texts |

### Actions

<kbd>↩</kbd> runs the first action, <kbd>⌘</kbd> <kbd>↩</kbd> the second, and <kbd>⌘</kbd> <kbd>K</kbd> shows all. An action has a `title` and one of these:

| Key | What it does |
|---|---|
| `open` | Opens a URL |
| `copy` | Copies, like `copy` above |
| `run` | Runs the command again, with these arguments added to its own |

Optional: a `shortcut` such as `"cmd+shift+m"` (`cmd`, `shift`, `opt`, `ctrl`), and `confirm`, a question to ask first.
