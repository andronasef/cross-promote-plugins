# Cross Promote Plugins

Show your own apps inside each other, with your own design. These are the client packages for a Cross Promote server.
They are headless: they fetch the promotions, keep them for offline use, apply the show limits set in the dashboard
and report impressions and clicks. Your app draws the card.

| Platform | Folder | Install |
| --- | --- | --- |
| Flutter | [flutter](flutter) | `git` dependency in `pubspec.yaml` |
| Expo / React Native | [expo](expo) | package file from the [latest release](https://github.com/andronasef/cross-promote-plugins/releases/latest) |
| Godot 4 | [godot](godot) | copy one script |

Not published to pub.dev or npm. All packages share one version, so pin a tag such as `v1.1.0`.

You need the address of a Cross Promote server and the ID of your app on it. There is no secret key in the client.

## License

[MIT](LICENSE)
