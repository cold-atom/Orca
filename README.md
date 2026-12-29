<div align="center">

<img src="docs/assets/brand/orca.png" alt="Orca logo" width="132">

# Orca

**The open-source AI development agent that feels at home in Godot.**

Inspect your project, understand editor context, propose Godot-aware changes, and run focused development workflows without giving up control of your files.

<p>
  <a href="https://github.com/cold-atom/Orca/releases/latest"><img src="https://img.shields.io/github/v/release/cold-atom/Orca?style=for-the-badge&label=Latest&color=111111&labelColor=000000" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/Open%20Source-MIT-111111?style=for-the-badge&labelColor=000000" alt="Open source under the MIT License"></a>
  <img src="https://img.shields.io/badge/Godot-4.7.2%20%2F%204.8-111111?style=for-the-badge&labelColor=000000" alt="Godot 4.7.2 / 4.8">
</p>

<a href="https://github.com/cold-atom/Orca/releases"><b>Download</b></a> &nbsp;|&nbsp;
<a href="#install">Install</a> &nbsp;|&nbsp;
<a href="#why-orca">Why Orca</a> &nbsp;|&nbsp;
<a href="#local-models">Local Models</a> &nbsp;|&nbsp;
<a href="#demo">Demo</a> &nbsp;|&nbsp;
<a href="CONTRIBUTING.md">Contribute</a>

</div>

<p align="center">
  <a href="docs/assets/videos/plan-work-mode.mp4">
    <img src="docs/assets/videos/plan-work-mode.gif" alt="Orca Plan-to-Work workflow demo" width="100%">
  </a>
</p>

<p align="center"><em>Move from read-only planning to reviewed implementation without losing control of the workflow. Click the animation to open the full-resolution video.</em></p>

Orca is an MIT-licensed AI agent built directly into the Godot editor. It combines project exploration, editor awareness, Godot-specific tools, reviewed changes, and bounded runtime workflows in one native editor dock.

Connect an **Orca Cloud account**, bring your own provider API key, or use a local model through **Ollama**, **LM Studio**, or another OpenAI-compatible server. Orca keeps the workflow visible: it shows what it is inspecting, validates supported edits, and applies changes under your chosen edit permissions.

**1.14.0 candidate — Agent File Analysis** lets an Agent combine Godot inspection
with short Python programs for unfamiliar files. Review the program, run it
locally and choose which results to share. See the [candidate changelog](CHANGELOG.md#1140)
or [download the latest published release](https://github.com/cold-atom/Orca/releases/latest).
For Windows updates from 1.13.0, use the [manual upgrade](docs/UPDATES.md#windows-upgrading-from-1130).

> Orca is not a general chatbot placed beside Godot. It is a Godot development tool designed around scenes, scripts, resources, project settings, editor state, and safe project changes.

## Why Orca?

### Designed for Godot

Orca runs as a Godot `EditorPlugin` inside the editor. It can inspect the active scene, selected nodes, scripts, project settings, resources, dependencies, and diagnostics, then open relevant files and Godot Help topics where you work.

### A controlled development workflow

- **Plan mode** is read-only. **Work mode** defaults to reviewed changes with Apply and Reject decisions.
- Proposals are validated and checked for stale or unsaved files before application. Applied changes can be reverted when the current project state still matches.
- Starting in 1.13.0, ask Work to create folders, move or rename files and folders, duplicate files, or delete with a recovery copy. [Project file operations](addons/orca/README.md#project-file-operations) always require review.
- Optional project Auto apply covers supported Godot script, scene and configuration edits under an explicit exact-project grant, with durable checkpoints and guarded Undo/Revert.
- Run a saved scene in a bounded Orca-owned process and inspect captured diagnostics without handing Orca arbitrary commands or process IDs.

### Use the providers that suit your workflow

Connect Orca Cloud, a hosted provider, or a compatible local model server. See [supported providers](#supported-providers) and the [provider setup guide](addons/orca/README.md).

### More Godot workflows

- Attach screenshots, GDScript, text, PDFs, selected media, structured assets and [unfamiliar files](addons/orca/README.md#file-attachments). The optional [Python analysis worker](addons/orca/README.md#isolated-file-analysis-experimental) targets Linux and Windows x86-64 and both Intel and Apple Silicon Macs. It can inspect up to four frozen files per run without a system Python installation.
- Inspect scene structure, animation data, APIs, project settings, and resource dependencies.
- Create and review Blender assets through the optional [Blender Asset Studio](docs/BLENDER.md).
- Browse prior project conversations and maintain a checklist for multi-step work.

## Demo

[![Watch the Orca demo on YouTube](https://img.youtube.com/vi/bgKvO-VXM1Y/maxresdefault.jpg)](https://www.youtube.com/watch?v=bgKvO-VXM1Y&t=2s)

Watch Orca explore a Godot project, propose changes, and help validate the result.

## Install

1. Download the latest Orca archive from [GitHub Releases](https://github.com/cold-atom/Orca/releases/latest).
2. Extract its `addons/orca/` directory into your Godot project's `addons/` directory.
3. Open the project in **Godot 4.7.2 or 4.8** and enable **Orca** in **Project > Project Settings > Plugins**.
4. Open the Orca dock, connect an Orca Cloud account or configure a provider, then send a prompt.

For provider setup and workflows, see the [add-on guide](addons/orca/README.md).
See [Remove Orca](docs/UPDATES.md#remove-orca) for local History, credentials
and shared helper caches.

## Supported Providers

- Orca Cloud (managed account access)
- OpenAI
- Google Gemini
- xAI
- DeepSeek
- Mistral
- Z.ai (GLM) / Zhipu AI (BigModel)
- Qwen / Alibaba Cloud Model Studio
- Anthropic / Claude native Messages API
- OpenRouter
- TrustedRouter
- MartLLM
- Microsoft Foundry / Azure
- Ollama
- LM Studio
- Local OpenAI-compatible servers
- Custom OpenAI-compatible endpoints

Provider capabilities, including image input and Agent tools, vary by profile. See the [provider setup guide](addons/orca/README.md) for configuration and compatibility details.

## Local Models

Orca can connect to local models served by **Ollama**, **LM Studio**, or another OpenAI-compatible server. Start the server, select the matching profile in Orca's Provider settings, then discover or enter a model ID. No API key is needed when your local server does not require one.

| Profile | Conventional endpoint | Model discovery | API key |
| --- | --- | --- | --- |
| Ollama | `http://127.0.0.1:11434/v1` | Native Ollama tags | Optional |
| LM Studio | `http://127.0.0.1:1234/v1` | Native LM Studio models | Optional |
| Local OpenAI-compatible | Your local `/v1` base URL | Compatible model list | Optional |

Local and editable profiles begin in Chat mode. To enable Agent tools, run **Test & Enable Agent tools** for the exact provider, endpoint, and model configuration. This bounded compatibility check does not guarantee that a model will use tools reliably on real tasks. See [local provider setup](addons/orca/README.md#providers-and-data).

## How Safety Works

- Plan mode does not expose project mutation or game-process operations.
- Work mode starts with reviewed changes. Every change still passes runtime permission, path, conflict, and validation checks.
- Project access is confined to `res://`; symbolic links and Orca's own add-on directory are protected.
- Known unsaved scripts and scenes are not overwritten by disk proposals.
- Tool calls, searches, reads, network waits, and Orca-owned game processes are bounded.

Orca complements source control, code review, backups, and project testing; it does not replace them. See the full [security model](SECURITY.md).

## Data And Privacy

Prompts, attachments, relevant editor context, and tool results may be sent to
the selected provider. Project History stores submitted images, inline text
and script references in local plaintext JSON. On-demand inspection keeps
original file bytes in memory and sends file details and selected evidence.
Unfamiliar references disclose file details by default. **Freeze** holds a
private temporary copy in the local worker. Experimental analysis
requires separate approval to run each program and to share its result. Replies
can quote previously sent material. BYOK keys are saved in Godot Editor
Settings; Orca Cloud refresh credentials use the OS vault and access tokens
stay in memory. See [Security](SECURITY.md) for exact disclosures and retention.

Optional **Help improve Orca** sharing starts off and requires an explicit
choice in System Settings. Inspectable daily metadata summaries use a random
editor-profile identifier, independently of Cloud accounts, and exclude conversation,
code, paths and raw logs. Linked reports expire after 30 days; identifier-free trends
remain for 12 months. See [exact fields, controls and retention](docs/ANALYTICS.md).

## Documentation

- [Provider setup and add-on guide](addons/orca/README.md)
- [Blender workflows](docs/BLENDER.md) · [Extensions](docs/EXTENSIONS.md)
- [Localization](docs/LOCALIZATION.md) · [Updates and releases](docs/UPDATES.md)
- [Changelog](CHANGELOG.md)
- [Security and privacy](SECURITY.md)
- [Development and architecture](DEVELOPMENT.md) · [Test guide](tests/README.md)

## Compatibility And Scope

Orca targets **Godot 4.7.2 and 4.8** with a single addon. Provider support and model quality vary; synthetic compatibility checks confirm a narrow protocol exchange, not general task quality. Runtime verification is bounded and cannot prove visual or gameplay correctness.

## Contributing

Contributions are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md), report bugs or request features through [GitHub Issues](https://github.com/cold-atom/Orca/issues/new/choose), and use [Discussions](https://github.com/cold-atom/Orca/discussions) for questions and early ideas.

## License

Orca is open-source software released under the [MIT License](LICENSE).
