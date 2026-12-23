# dotfiles

Managed with [chezmoi](https://www.chezmoi.io/) for macOS and Linux.

## Setup on a new machine

### macOS

```sh
brew install chezmoi && chezmoi init --apply joaopmpinheiro
```

### Linux

```sh
sh -c "$(curl -fsLS get.chezmoi.io/lb)" -- init --apply joaopmpinheiro
```

## Daily workflow

- Edit a managed file directly, then pull changes into the repo:
  ```sh
  chezmoi re-add ~/.zshrc
  ```
- Or edit the template/source directly and apply:
  ```sh
  chezmoi edit ~/.zshrc
  chezmoi diff
  chezmoi apply
  ```
- Track a new file:
  ```sh
  chezmoi add ~/.config/some-tool/config
  ```
- Commit and push:
  ```sh
  chezmoi cd
  git add -A && git commit -m "Update configs" && git push
  ```
- Pull updates on another machine:
  ```sh
  chezmoi update
  ```
