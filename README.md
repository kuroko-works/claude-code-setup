# Claude Code の設定

Windows 11 + VS Code で使っている Claude Code の設定から、誰でも使える部分を抜き出したものです。仕事の内容に依存するスキルは入れていません。

## 中身

| 場所 | 内容 |
|---|---|
| [CLAUDE.md](CLAUDE.md) | 全プロジェクト共通の指示(文体、安全ルール、エラー対応) |
| [tools.md](tools.md) | 使っている拡張機能、プラグイン、MCP、基本設定 |
| [skills/](skills/) | スキル5個 |
| [agents/](agents/) | サブエージェント4個 |
| [hooks/](hooks/) | 削除や上書きの前に自動でバックアップするフック |

### スキル

| 名前 | できること |
|---|---|
| grill-me | 作り始める前に、選択式の質問で要件を詰める |
| council | 大きな判断を5人の助言役に検討させる |
| humanize-jp | 日本語の文章からAIっぽさを取る |
| loop-with-skepticism | 作成、辛口の採点、修正を繰り返して仕上げる |
| env-secret-edit | パスワードをチャットに貼らずにファイルを編集する |

### サブエージェント

| 名前 | 役割 |
|---|---|
| skeptic-evaluator | 成果物を別の目で採点する |
| secret-scanner | 秘密情報の書き込みを探す |
| skill-reviewer | スキルの抜けや危険な点を点検する |
| readonly-researcher | 書き込みをせずに調べ物をする |

## Codex で使う場合

下の説明はClaude Code用です。Codexの場合は [codex/README.md](codex/README.md) を読んでください。**Claude Code用のフックはCodexに入れないでください。** 確認が必要な削除が、そのまま実行されます。

## 使い方

必要なファイルを `~/.claude/` の同じ名前のフォルダにコピーします。`CLAUDE.md` は丸ごと置き換えず、欲しい項目を自分の指示に書き足してください。

### 自動バックアップのフック

1. `hooks/` の4ファイルを `~/.claude/hooks/` にコピーします。
2. `~/.claude/settings.json` に次を足します。`<ユーザー名>` は自分の名前に変えます。

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Write",
        "hooks": [{ "type": "command", "command": "powershell.exe -NoProfile -ExecutionPolicy Bypass -File \"C:\\Users\\<ユーザー名>\\.claude\\hooks\\check-overwrite.ps1\"" }]
      },
      {
        "matcher": "Bash|PowerShell",
        "hooks": [{ "type": "command", "command": "powershell.exe -NoProfile -ExecutionPolicy Bypass -File \"C:\\Users\\<ユーザー名>\\.claude\\hooks\\check-delete.ps1\"" }]
      }
    ]
  }
}
```

バックアップは `~/.claude/auto-backup/` にたまり、自動では消えません。NASなどに退避したいときは、`backup-messages.json` の `evac_root` にフォルダを書きます。空のままだと、ネットワーク上のファイルや50MBを超えるファイルは確認画面が出ます。

このフックはすべての削除を捕まえるものではありません。`rm` と `Remove-Item` の形を見ているだけなので、大事なデータのバックアップは別に取ってください。また、コマンドに一時フォルダ(`AppData\Local\Temp`)の場所が含まれていると、そのコマンドは確認も控えもなしで通ります。

## 注意

自分の環境に合わせて作ったものです。動作は保証しません。
