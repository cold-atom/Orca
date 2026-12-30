"""Validate shipped PO catalogs and directly authored Orca interface strings."""

import ast
from collections import Counter
from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1] / "addons" / "orca"
UI_FILES = (
    "bounded_confirmation", "extensions_view", "connector_card", "connector_dialog", "mcp_read_card", "blender_setup_panel", "blender_change_card", "blender_preview_view",
    "settings_view", "chat_window", "history_view", "change_card",
    "input_map_change_card", "main_scene_change_card", "project_settings_change_card",
    "scene_change_card", "external_text_save_card", "tool_activity_card", "tool_activity_group", "card_header", "task_list_panel",
    "mode_switch_card", "isolated_job_review_card", "isolated_tools_panel", "image_attachment_tray",
    "script_reference_tray", "connection_setup_panel", "update_panel", "support_card", "startup_check_card",
    "local_asset_import_card", "asset_reference_panel", "configured_commands_panel", "configured_command_card", "project_file_card",
)
STRING = re.compile(r'"(?:[^"\\]|\\.)*"')
PLACEHOLDER = re.compile(r"%(?:[-+0-9.# ]*)[sdifuxX]")


def parse_po(text):
    """The deliberately small shipped format: headers and singular UTF-8 entries."""
    entries = {}
    current = None
    target = None
    for line in text.splitlines():
        if not line.strip():
            if current:
                if current in entries:
                    raise ValueError(f"Duplicate message: {current}")
                entries[current] = target
            current = target = None
        elif line.startswith("msgid "):
            current = ast.literal_eval(line[6:])
        elif line.startswith("msgstr "):
            target = ast.literal_eval(line[7:])
        elif line.startswith('"'):
            if target is None:
                raise ValueError("Unexpected continuation")
            target += ast.literal_eval(line)
        elif not line.startswith("#"):
            raise ValueError(f"Unsupported PO line: {line}")
    if current:
        if current in entries:
            raise ValueError(f"Duplicate message: {current}")
        entries[current] = target
    return entries


class TranslationCatalogTest(unittest.TestCase):
    maxDiff = None

    def test_catalog_parity_and_format_contracts(self):
        catalogs = [parse_po((ROOT / "translations" / name).read_text(encoding="utf-8"))
                    for name in ("zh_CN.po", "es.po", "ja.po", "ko.po")]
        for catalog in catalogs:
            self.assertEqual(catalogs[0].keys(), catalog.keys())
            for source, translated in catalog.items():
                with self.subTest(source=source, translated=translated):
                    self.assertTrue(translated and translated.strip())
                    self.assertEqual(PLACEHOLDER.findall(source), PLACEHOLDER.findall(translated))
                    self.assertEqual(Counter(re.findall(r"</?[a-z]+>", source)),
                                     Counter(re.findall(r"</?[a-z]+>", translated)))

    def test_fixed_ui_text_has_translations(self):
        catalog = parse_po((ROOT / "translations" / "es.po").read_text(encoding="utf-8"))
        # Technical identities and original user/source data are intentional.
        unchanged = {"ORCA", "Orca", "API", "Chat Completions", "GitHub", "GDScript",
                     "English", "简体中文", "Español", "日本語", "한국어", "s", "gpt-4o", "Unknown model",
                     "Conversation", "No prompt preview", "Image", "Pasted image.png", "Free", "Godot "}
        markers = re.compile(r"\.(?:text|tooltip_text|placeholder_text|dialog_text|ok_button_text|accessibility_name|title)\s*=|(?:_field_label|_about_heading|add_item|popup_message|Localization\.bind)\(|(?<!\w)(?:_label|_button)\(")
        missing = set()
        for name in UI_FILES:
            for line in (ROOT / "scripts" / f"{name}.gd").read_text(encoding="utf-8").splitlines():
                if not markers.search(line):
                    continue
                for token in STRING.findall(line):
                    value = ast.literal_eval(token)
                    if not value or value in unchanged or value.startswith(("res://", "http", "[", "#")):
                        continue
                    if not (value[0].isupper() and (value.isupper() or " " in value or value[1:].islower())):
                        continue
                    if value not in catalog:
                        missing.add(value)
        for scene in (ROOT / "scenes").glob("*.tscn"):
            for match in re.finditer(r'^(?:text|tooltip_text|placeholder_text) = ("(?:[^"\\]|\\.)*")', scene.read_text(encoding="utf-8"), re.M):
                value = ast.literal_eval(match[1])
                if value and value not in unchanged and value not in catalog:
                    missing.add(value)
        self.assertEqual(sorted(missing), [])

    def test_duplicate_messages_are_rejected(self):
        with self.assertRaises(ValueError):
            parse_po('msgid "Apply"\nmsgstr "Aplicar"\n\nmsgid "Apply"\nmsgstr "Aplicar"\n')

    def test_attachment_tooltips_and_errors_have_translations(self):
        catalog = parse_po((ROOT / "translations" / "es.po").read_text(encoding="utf-8"))
        files = (ROOT / "scripts" / "text_attachments.gd").read_text(encoding="utf-8")
        chat = (ROOT / "scripts" / "chat_window.gd").read_text(encoding="utf-8")
        tooltip = chat.split("func _sync_image_button(", 1)[1].split("\nfunc ", 1)[0]
        labels = [ast.literal_eval(s) for s in STRING.findall(tooltip) if s[1].isupper()]
        labels.extend(re.findall(r'const \w+_ERROR := "([^"]+)"', files))
        references = (ROOT / "scripts" / "file_references.gd").read_text(encoding="utf-8")
        labels.extend(ast.literal_eval(s) for s in re.findall(r'const (?:\w+_ERROR|\w+_DETAILS|DETAILS|DRAFT_EXPIRED|EXPIRED_ACTIVITY) := ("[^"]+")', references))
        freeze_errors = chat.split("func _reference_status_message(", 1)[1].split("\nfunc ", 1)[0]
        labels.extend(re.findall(r'return "([^"]+)"', freeze_errors))
        manager = (ROOT / "scripts" / "attachment_manager.gd").read_text(encoding="utf-8")
        labels.extend(re.findall(r'const \w+_ERROR := "([^"]+)"', manager))
        worker = (ROOT / "scripts" / "pdf_attachment_worker.gd").read_text(encoding="utf-8")
        labels.extend(re.findall(r'const (?:\w+_ERROR|FAILED|CANCELLED) := "([^"]+)"', worker))
        errors = worker.split("const ERRORS := {", 1)[1].split("\n}", 1)[0]
        labels.extend(re.findall(r'"[^"]+": "([^"]+)"', errors))
        media_worker = (ROOT / "scripts" / "media_attachment_worker.gd").read_text(encoding="utf-8")
        media_errors = media_worker.split("const ERRORS := {", 1)[1].split("\n}", 1)[0]
        labels.extend(re.findall(r'"video_(?:duration|index)": "([^"]+)"', media_errors))
        labels.extend(["Inspect attachments", "List attachments", "Read attachment", "Search attachment",
                       "Render PDF page", "PDF documents", "PDF · %d bytes",
                       "Choose up to four images and four other files or scripts.",
                       "Preparing Orca’s verified PDF worker. Send again when it’s ready.",
                       "Video files", "Audio files", "Media · %d bytes", "Sample video frame", "Measure audio levels",
                       "Media inspection needs Orca’s verified Linux media worker. Your draft has been kept.",
                       "3D assets, fonts and ZIP archives", "Structured asset · %d bytes",
                       "List asset structure", "Inspect ZIP entry",
                       "Structured assets need a model with structured asset inspection tools. Your draft has been kept.",
                       "Full text on Send", "Full text attached", "Searchable this turn", "Script source",
                       "Script snapshot", "PDF pages", "Video samples", "Audio levels", "Structure only",
                       "ZIP entries", "Uninspected", "File receipt", "List file references",
                       "Reattach for another turn.", "Unsaved editor snapshot", "Saved disk snapshot",
                       "A bounded source snapshot is sent when you press Send.", "\nPartial source: lines 1–%d of %d",
                       "Reference only · %d bytes\nReattach to list this file in a later turn.",
                       "Reference only · %d bytes\nFrozen locally and still uninspected. An isolated job needs separate Run approval.",
                       "The model can request page text or selected page images this turn.\nImages require confirmed vision. Local OCR is unavailable.",
                       "The model can request stream details and audio levels this turn.\nSelected video frames require confirmed vision.",
                       "The model can request stream details and audio levels this turn.",
                       "A compatible Agent can inspect this WAV locally.\nOrca asks before sending an eligible WAV in full to OpenAI’s audio model.",
                       "The model can request structure and eligible ZIP text excerpts this turn.",
                       "The model can inspect structure this turn. Dependencies stay unopened.",
                       "Listed file details only. The files remain uninspected.",
                       "Choose up to four images, four files or scripts, and 24 file references."])
        labels.extend(re.findall(r'\{"error": "([^"]+)"\}', files))
        self.assertGreaterEqual(len(labels), 8)
        self.assertEqual(sorted(set(labels) - catalog.keys()), [])

    def test_configured_command_settings_errors_have_translations(self):
        catalog = parse_po((ROOT / "translations" / "es.po").read_text(encoding="utf-8"))
        settings = (ROOT / "scripts" / "configured_commands.gd").read_text(encoding="utf-8")
        settings = settings.split("static func remove(", 1)[1].split("static func run(", 1)[0]
        errors = re.findall(r'(?:return|error =)\s+"([^"\n]+)"', settings)
        self.assertTrue(errors)
        self.assertEqual(sorted(set(errors) - catalog.keys()), [])

    def test_isolated_job_review_details_and_status_have_translations(self):
        catalog = parse_po((ROOT / "translations" / "es.po").read_text(encoding="utf-8"))
        card = (ROOT / "scripts" / "isolated_job_review_card.gd").read_text(encoding="utf-8")
        proposal = (ROOT / "scripts" / "isolated_job_proposal.gd").read_text(encoding="utf-8")
        resources = (ROOT / "scripts" / "isolated_resource_proposal.gd").read_text(encoding="utf-8")
        templates = re.findall(r'^\s+\[("(?:[^"\\]|\\.)*"), \[', card, re.M)
        templates += re.findall(r'(?:details\.insert\(\d+, |details\.(?:append|push_front)\(|details\[\d+\] = |status\.append\()\[("(?:[^"\\]|\\.)*"),', card)
        # Model-facing tool receipts are protocol text and deliberately never localized.
        messages = proposal.split("const MESSAGES :=", 1)[1].split("\n}", 1)[0]
        messages += '\nconst HISTORY_SUMMARY := ' + re.search(
            r'^const HISTORY_SUMMARY := ("(?:[^"\\]|\\.)*")$', proposal, re.M
        )[1]
        messages += resources.split("const MESSAGES :=", 1)[1].split("\n}", 1)[0]
        templates += re.findall(r'(?:=|":) ("(?:[^"\\]|\\.)*")', messages)
        templates += re.findall(r'^\s+\[("(?:[^"\\]|\\.)*"),\s*$', card, re.M)
        labels = {ast.literal_eval(line) for line in templates} | {
            "List isolated tools", "Inspect isolated result", "Listed verified isolated tools.",
            "Prepare isolated dependency", "Look up isolated documentation",
            "Import isolated preview", "%s\nPNG: %d × %d · %d bytes\nSHA-256: %s",
            "Apply copies these exact preview bytes. Godot import is verified separately.",
        }
        self.assertIn("\nLocal log preview: %d of %d observed bytes.", labels)
        self.assertIn("There is no eligible isolated job result for this turn.", labels)
        self.assertEqual(sorted(labels - catalog.keys()), [])


if __name__ == "__main__":
    unittest.main()
