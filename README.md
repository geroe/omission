# Omission

A [Transmission](https://transmissionbt.com/) widget for the [Omarchy](https://omarchy.org/) bar. It talks to a Transmission server on this machine or on another host.

<p>
  <img src="preview.png" alt="The bar widget with total speeds, and the panel below it with the server address, download and upload speed, and no active downloads" width="420">
</p>

## What it shows

**In the bar**

- Total download and upload speed across all torrents. The widget is dimmed when both are zero.
- A download icon while there is no server set up or no answer yet (dimmed if not set up).
- An alert icon when the server can't be reached, rejects the login or returns an error.
- Hover for the speeds with units.

**In the panel**

- Total download and upload speed.
- Active downloads only: torrents that are downloading and receiving data right now. Seeding, paused, queued and stalled torrents are not listed.
- For each: name, progress, speed and time left, fastest first. Up to 40 are listed, followed by a count of the rest.
- Hover a cut-off name to see it in full.
- Click the server address in the header to open the server in your browser.

The data refreshes every 5 seconds, or every 2 seconds while the panel is open. Omission only reads from the server: it can't add, pause or remove torrents.

## Controls

| Input | Action |
| --- | --- |
| Left click on the widget | Open or close the panel |
| Right click on the widget | Refresh now |
| Gear button, or `s` | Open or close settings |
| `r` | Refresh now |
| Up/Down, or `k`/`j` | Scroll |
| `Enter` in settings | Next field; on the password field, save |
| `Esc` | In a settings field, go back to the overview (close the panel if no server is set up); otherwise close the panel |

## Languages

The interface follows the language set in Omarchy, and falls back to English. Included: English, Arabic, Bengali, Chinese (Simplified), French, German, Hindi, Indonesian, Italian, Japanese, Korean, Portuguese (Portugal and Brazil), Russian, Spanish, Turkish, Urdu and Vietnamese.

Speed and time units (`MB/s`, `h`, `m`) are the same in every language. Corrections from native speakers are welcome; to add a language, copy `i18n/en.json` to `i18n/<code>.json`, using Omarchy's language code.

## Requirements

- Omarchy 4 with shell plugin support.
- A Transmission server with remote access (RPC) enabled and reachable from this machine. The default port is 9091. If the server restricts which addresses or host names may connect, allow this one.

## Install

    omarchy plugin add https://github.com/geroe/omission.git --enable

Then click the widget and enter the server address, username and password. Leave username and password empty if the server doesn't ask for them. **Save** tests the connection and returns to the overview when it works.

<p>
  <img src="docs/settings.png" alt="The settings page with server address, username and password fields, a Show button and a Save button" width="420">
</p>

The address can be given as `nas:9091`, `http://nas:9091` or `https://example.com/transmission/web/`. Without a scheme, `http://` is assumed. The server must use the standard `/transmission/rpc` path.

## Your login

The address, username and password are stored as plain text in `~/.local/state/omarchy/omission/config.json`, readable only by your user (mode 0600). They are never written to the plugin folder or `shell.json`.

Over `http://` the login is sent unencrypted. Use `https://` or a VPN if the server is outside a network you trust.

## Update and uninstall

    omarchy plugin update geroe.omission
    omarchy plugin remove geroe.omission

Removing the plugin keeps your saved login. To delete it too:

    rm -r ~/.local/state/omarchy/omission

## Development

    ./install.sh               # install this checkout and restart the shell
    node tests/model.test.js   # model tests (needs Node.js)

`install.sh` replaces an installed copy of the plugin, except one added with `omarchy plugin add`. Run `omarchy-restart-shell` after editing an installed copy; live reload doesn't always apply QML changes.

| File | Contents |
| --- | --- |
| `manifest.json` | Plugin metadata |
| `Panel.qml` | Bar widget, panel and settings |
| `Model.js` | URL, login, parsing and formatting helpers |
| `i18n/*.json` | Interface text, one file per language |
| `preview.png`, `docs/` | Screenshots used in this README and the plugin marketplace |

## License

[MIT](LICENSE)
