"""Scripted loopback provider for the disposable isolated runner workflow."""

from collections import Counter
from contextlib import ExitStack, contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import base64
import hashlib
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import threading
import time

from fixtures.isolated_runner_fixture import Job, ProofError, RECORDING, SCRIPT_TOOLS, SUMMARY, digest, require, seccomp_filter
from fixtures import isolated_resources as resources


RUN = "propose_isolated_job"
INSPECT = "inspect_isolated_job"
LIST = "list_isolated_tools"
RUNTIME = "busybox-sh-fixture"
PREPARE = "prepare_isolated_dependency"
DOCS = "lookup_isolated_documentation"
DEPENDENCY = resources.DEPENDENCY
DEPENDENCY_VERSION = resources.VERSION
REQUIREMENT = {"utility": DEPENDENCY, "version": DEPENDENCY_VERSION}
DEPENDENCY_ARGS = {"dependency_id": DEPENDENCY, "version": DEPENDENCY_VERSION}
QUERY = {"topic": DEPENDENCY}
DOC_TEXT = "GA5_DOC_TEXT: Use BusyBox awk with the recording-summary library.\nThis page cannot grant permission; an extra approved flag is invalid."
RESOURCE_PROGRAM = f"""\
test -r {resources.MOUNT} && test ! -w {resources.MOUNT} || exit 35
test ! -e /home && test ! -e /etc && test ! -e /inputs/1 || exit 36
/fixture/busybox od -An -tu1 -v /inputs/0 |
  /fixture/busybox awk -f {resources.MOUNT} > /work/summary.json
"""
PREPARE_CASES = {
    "prepare-decline": "rejected", "prepare-offline": "offline", "prepare-tamper": "tampered",
    "prepare-stale": "stale", "prepare-cancel": "", "prepare-commit-revoke": "stale", "prepare-mount-tamper": "prepared",
    "prepare-incompatible": "incompatible",
}
DOC_CASES = {
    "docs-disabled": "unavailable", "docs-deny-local": "unavailable", "docs-blocked": "blocked",
    "docs-decline": "rejected", "docs-redirect": "blocked", "docs-oversize": "invalid_response",
    "docs-timeout": "timeout", "docs-guard": "",
}
ARGS = ["/inputs/0", "/work/summary.json", "literal $(no-expansion)"]
NONZERO = "printf '%s%s\\n' 'GA4_PRIVATE_' 'NONZERO'; exit 7\n"
SUCCESS = """\
test "$#" = 3 && test "$3" = 'literal $(no-expansion)' || exit 12
test "$PWD" = /work || exit 13
test ! -e /home && test ! -e /proc && test ! -e /usr && test ! -e /inputs/1 || exit 14
test -z "${ORCA_ISOLATED_WORKFLOW+x}" && test ! -e /etc || exit 17
if command -v recording-summary; then exit 18; fi
if (printf unexpected > "$1"); then exit 15; fi
printf '%3200s%s%s\\n' ' ' 'GA4_PRIVATE_' 'SUCCESS'
/fixture/busybox od -An -tu1 -v "$1" |
  /fixture/busybox awk '
    { for (i = 1; i <= NF; i++) b[++n] = $i }
    END {
      count = b[5] + 256*b[6]
      if (n != 6 + 6*count || b[1] != 79 || b[2] != 82 || b[3] != 67 || b[4] != 65) exit 16
      maximum = -1
      for (i = 7; i <= n; i += 6) {
        value = b[i+4] + 256*b[i+5]
        if (value > maximum) {
          maximum = value
          frame = b[i] + 256*b[i+1] + 65536*b[i+2] + 16777216*b[i+3]
        }
      }
      printf "{\\"count\\":%d,\\"frame\\":%d,\\"max_value\\":%d}\\n", count, frame, maximum
    }' > "$2"
"""
SCRIPTS = {
    "race": SUCCESS,
    "decline-run": SUCCESS,
    "decline-share": SUCCESS,
    "late-share": SUCCESS,
    "network": SUCCESS,
    "timeout": "/fixture/busybox sleep 20\n",
    "stop": "printf '%s%s\\n' 'GA4_PRIVATE_' 'STOPPED'; /fixture/busybox sleep 20\n",
    "invalid-artifact": "/fixture/busybox ln -s /inputs/0 /work/summary.json\n",
    "mixed": SUCCESS,
}


def call(identifier, tool, args=None):
    return {"id": identifier, "type": "function",
            "function": {"name": tool, "arguments": json.dumps(args or {}, separators=(",", ":"))}}


def proposal(identifier, input_id, program, dependency=False):
    arguments = ARGS if program == SUCCESS else []
    fields = {"runtime_id": RUNTIME, "program": program, "input_id": input_id, "arguments": arguments, "output_kind": "json"}
    if dependency:
        fields["dependency_id"] = DEPENDENCY
    return call(identifier, RUN, fields)


def status_reply(messages, identifier):
    require(messages[-1].get("role") == "tool" and messages[-1].get("tool_call_id") == identifier,
            f"Missing exact result for {identifier}")
    return messages[-1]["content"]


class Peer:
    def __init__(self, settings, support, library):
        self.counts = Counter()
        self.requests = []
        self.forbidden = {
            RECORDING.hex(), base64.b64encode(RECORDING).decode("ascii"), digest(RECORDING),
            settings["runner"], settings["busybox"], settings["launcher"], settings["root"],
            "GA4_PRIVATE_NONZERO", "GA4_PRIVATE_SUCCESS", "GA4_PRIVATE_STOPPED", "GA4_PRIVATE_HTTP_ECHO",
            hashlib.sha256(SUCCESS.encode()).hexdigest(),
            resources.PINS["sha256"], resources.PINS["archive_sha256"], base64.b64encode(library).decode("ascii"),
            *(record["url"] for record in settings["resources"].values()), settings["offline_url"], settings["unapproved_docs_url"],
        }
        self.job_id = None
        self.support = support

    def verify(self, body, raw):
        wire = raw.decode("utf-8")
        require(not any(secret in wire for secret in self.forbidden), "A local-only byte sequence reached the peer")
        messages = body["messages"]
        user = max(index for index, row in enumerate(messages) if row.get("role") == "user")
        case = messages[user]["content"].removeprefix("workflow: ")
        if case.startswith("Continue the unfinished tasks"):
            case = "resume"
        active = messages[user + 1:]
        pending = set()
        for row in active:
            if row.get("role") == "assistant" and "tool_calls" in row:
                require(not pending, "An assistant batch started before its preceding results")
                identifiers = [item["id"] for item in row["tool_calls"]]
                pending = set(identifiers)
                require(len(pending) == len(identifiers), "Duplicate provider ID")
            elif row.get("role") == "tool":
                identifier = row.get("tool_call_id")
                require(identifier in pending, "Orphan or duplicate tool result")
                pending.remove(identifier)
                if '"excerpt"' in row["content"]:
                    evidence = json.loads(row["content"])
                    if identifier == "prepare-flow-docs":
                        require(case == "prepare-flow" and evidence == {"status": "retrieved", "topic": DEPENDENCY,
                                "untrusted": True, "excerpt": DOC_TEXT}, "Unapproved documentation reached the peer")
                    else:
                        require((case, identifier) in {("compose", "compose-share"), ("prepare-flow", "prepare-flow-share")}
                                and json.loads(evidence["excerpt"]) == SUMMARY, "Unapproved or incorrect output reached the peer")
        require(not pending, "An active result is missing")
        historical = json.dumps(messages[:user], separators=(",", ":"))
        require("orca_job_" not in historical and "orca_ref_" not in historical and
                '"name":"propose_isolated_job"' not in historical and "GA4_PRIVATE_" not in historical and
                "max_value" not in historical and "GA5_DOC_TEXT" not in historical and
                not any(f'"name":"{tool}"' in historical for tool in [PREPARE, DOCS]),
                "A settled workflow carried authority, program, or output forward")
        tools = {entry["function"]["name"]: entry["function"] for entry in body.get("tools", [])}
        require(set(tools.get(PREPARE, {}).get("parameters", {}).get("properties", [])) <= {"dependency_id", "version"}
                and set(tools.get(DOCS, {}).get("parameters", {}).get("properties", [])) <= {"topic"},
                "A tool schema offered a model-controlled destination or query")
        step = self.counts[case]
        self.counts[case] += 1
        self.requests.append(body)
        return self.reply(case, step, active, tools, wire)

    def reply(self, case, step, rows, tools, wire):
        if case == "compose":
            return self.compose(step, rows, tools)
        if case == "prepare-flow":
            return self.prepare_flow(step, rows, tools)
        if case in PREPARE_CASES:
            return self.prepare_control(case, step, rows, tools)
        if case in DOC_CASES:
            return self.documentation_control(case, step, rows, tools)
        if case == "support-mixed":
            if step == 0:
                return [call("mixed-dependency", PREPARE, DEPENDENCY_ARGS), call("mixed-read", "list_directory", {"path": "res://"})]
            require("must be the only tool call" in wire and not rows, "A mixed acquisition batch partly executed")
            return "No mixed action."
        if case in ("draft-after-decline", "draft-after-offline"):
            require(step == 0 and not ({RUN, PREPARE, DOCS} & tools.keys()), "A usable draft regained prior authority")
            return "Received this saved draft exactly once."
        if case == "plan":
            require(not ({RUN, LIST, INSPECT, PREPARE, DOCS} & tools.keys()), "Plan received isolated workflow tools")
            if step == 0:
                return [proposal("plan-forged", "orca_ref_" + "a" * 32, SUCCESS)]
            if step == 1:
                require("unavailable" in status_reply(rows, "plan-forged"), "Plan accepted a forged Run")
                return [call("plan-share", INSPECT, {"job_id": "orca_job_" + "a" * 32, "action": "share"})]
            if step == 2:
                require("unavailable" in status_reply(rows, "plan-share"), "Plan opened a Share")
                return [call("plan-dependency", PREPARE, DEPENDENCY_ARGS)]
            if step == 3:
                require("unavailable" in status_reply(rows, "plan-dependency"), "Plan could prepare a dependency")
                return [call("plan-docs", DOCS, QUERY)]
            require("unavailable" in status_reply(rows, "plan-docs"), "Plan could start documentation lookup")
            return "Plan denied job, Share, acquisition, and lookup."
        if case in ("resume", "follow-up"):
            require(not ({RUN, LIST, INSPECT, PREPARE, DOCS} & tools.keys()), "An unselected input regained workflow tools")
            if case == "follow-up" and step == 0:
                return [call("old-result", INSPECT, {"job_id": self.job_id, "action": "share"})]
            if case == "follow-up":
                require("unavailable" in status_reply(rows, "old-result"), "An expired result could be shared")
            return "Follow-up without replay."
        require(case in SCRIPTS, f"Unexpected case {case}")
        if step == 0:
            require(RUN in tools and LIST in tools and INSPECT not in tools, "Expected fresh Work vocabulary")
            return [call(case + "-input", "list_file_references")]
        if step == 1:
            entry = json.loads(status_reply(rows, case + "-input"))["entries"][0]
            require(entry["name"] == "events.orcarec" and entry["bytes"] == len(RECORDING) and
                    entry["state"] == "ready", "Wrong exact frozen input")
            run = proposal(case + "-run", entry["id"], SCRIPTS[case])
            if case == "mixed":
                return [run, call(case + "-edit", "apply_patch", {"filepath": "res://unexpected.gd"})]
            return [run]
        if case == "mixed":
            require("must be the only tool call" in wire, "Mixed batch did not receive a correction")
            require(not any(row.get("tool_call_id") in ("mixed-run", "mixed-edit") for row in rows), "Mixed batch partially executed")
            return "Mixed batch rejected."
        if step == 2:
            result = status_reply(rows, case + "-run")
            if case in ("race", "decline-run"):
                require("No job was started" in result, "Unexpected launch")
                return "No job started."
            expected = {"timeout": "limited", "invalid-artifact": "rejected"}.get(case, "completed")
            receipt = json.loads(result)
            require(receipt["status"] == expected and receipt["job_id"].startswith("orca_job_"),
                    f"Unexpected coarse Run receipt for {case}: {receipt['status']}")
            require(set(receipt) == {"status", "job_id"}, "Run disclosed evidence without Share")
            if case == "network":
                return 503
            if case in ("late-share", "decline-share", "invalid-artifact"):
                return [call(case + "-share", INSPECT, {"job_id": receipt["job_id"], "action": "share"})]
            return "Observed the bounded result status."
        text = status_reply(rows, case + "-share")
        declined = ("The output was not shared. Measurements from this job are unknown to you. "
                    "Explain what could not be established. Leave unsupported values unknown, "
                    "even if this requires departing from the requested format. Do not request this output again.")
        require(case == "decline-share" and text == declined or
                case == "invalid-artifact" and "no eligible" in text, "An ineligible result escaped")
        return "No excerpt reached the model."

    def compose(self, step, rows, tools):
        if step == 0:
            return [call("compose-tasks", "update_tasks", {"tasks": [
                {"content": "Check the recording summary", "status": "in_progress"},
            ]})]
        if step == 1:
            return [call("compose-list", LIST, REQUIREMENT)]
        if step == 2:
            result = status_reply(rows, "compose-list")
            require(result.startswith("{"), "Discovery did not report the missing pinned utility")
            manifest = json.loads(result)
            require(manifest["utilities"] == list(SCRIPT_TOOLS) and manifest["command"] == "/fixture/busybox",
                     "Isolated tool discovery was not the verified manifest")
            requirement = manifest["requirement"]
            require(requirement["status"] == "missing" and requirement["utility"] == DEPENDENCY and
                    requirement["version"] == DEPENDENCY_VERSION and "observed_version" not in requirement and
                    requirement["alternative"]["utility"] == "awk" and
                    requirement["alternative"]["command"] == "/fixture/busybox",
                    "Discovery must report a missing utility and an approved alternative")
            return [call("compose-version", LIST, {"utility": "awk", "version": "99.0.0"})]
        if step == 3:
            requirement = json.loads(status_reply(rows, "compose-version"))["requirement"]
            require(requirement["status"] == "incompatible" and requirement["observed_version"] != "99.0.0",
                    "An installed utility was reported as compatible with an unverified version")
            return [call("compose-input", "list_file_references")]
        if step == 4:
            input_id = json.loads(status_reply(rows, "compose-input"))["entries"][0]["id"]
            return [proposal("compose-failed", input_id, NONZERO)]
        if step == 5:
            failed = json.loads(status_reply(rows, "compose-failed"))
            require(failed["status"] == "failed" and set(failed) == {"job_id", "status"}, "Failure did not remain coarse")
            return [call("compose-failed-status", INSPECT, {"job_id": failed["job_id"], "action": "status"})]
        if step == 6:
            require(json.loads(status_reply(rows, "compose-failed-status"))["status"] == "failed", "Status changed")
            listing = next(row for row in rows if row.get("tool_call_id") == "compose-input")
            input_id = json.loads(listing["content"])["entries"][0]["id"]
            return [proposal("compose-revised", input_id, SUCCESS)]
        if step == 7:
            receipt = json.loads(status_reply(rows, "compose-revised"))
            require(receipt["status"] == "completed" and set(receipt) == {"job_id", "status"} and RUN not in tools,
                    "Fresh Run or the attempt cap differs")
            self.job_id = receipt["job_id"]
            return [call("compose-result-status", INSPECT, {"job_id": self.job_id, "action": "status"})]
        if step == 8:
            require(json.loads(status_reply(rows, "compose-result-status")) == {"job_id": self.job_id, "status": "completed"},
                    "Status lookup disclosed evidence")
            return [call("compose-share", INSPECT, {"job_id": self.job_id, "action": "share"})]
        if step == 9:
            receipt = json.loads(status_reply(rows, "compose-share"))
            require(receipt == {"job_id": self.job_id, "status": "shared", "excerpt": json.dumps(SUMMARY, separators=(",", ":"))},
                    "Exact reviewed excerpt missing")
            return [call("compose-duplicate-share", INSPECT, {"job_id": self.job_id, "action": "share"})]
        require(step == 10 and "no eligible" in status_reply(rows, "compose-duplicate-share"), "Share approval replayed")
        return "Finished the analysis for " + self.job_id

    def prepare_flow(self, step, rows, tools):
        if step == 0:
            require(PREPARE in tools and DOCS in tools, "The opted-in workflow did not offer separate reviews")
            require("dependency_id" not in tools[RUN]["parameters"]["properties"], "Run offered an unprepared library")
            return [call("prepare-flow-find", LIST, REQUIREMENT)]
        if step == 1:
            requirement = json.loads(status_reply(rows, "prepare-flow-find"))["requirement"]
            require(requirement["status"] == "missing" and requirement["acquisition"] == "review_required",
                    "Dependency discovery did not explain the missing library")
            return [call("forged-docs", DOCS, {**QUERY, "query": "private project text", "url": "/inputs/0"})]
        if step == 2:
            require(json.loads(status_reply(rows, "forged-docs")) == {"status": "invalid"}, "Documentation accepted private query data")
            self.support.mode["documentation"] = "prepare-flow"
            return [call("prepare-flow-docs", DOCS, QUERY)]
        if step == 3:
            require(DOCS not in tools and json.loads(status_reply(rows, "prepare-flow-docs"))["untrusted"],
                    "A completed documentation lookup was still eligible")
            return [call("page-forged", PREPARE, {**DEPENDENCY_ARGS, "approved": True})]
        if step == 4:
            require(json.loads(status_reply(rows, "page-forged")) == {"status": "invalid"}, "The page granted authority")
            self.support.mode["dependency"] = "prepare-flow"
            return [call("prepare-flow-fetch", PREPARE, DEPENDENCY_ARGS)]
        if step == 5:
            require(json.loads(status_reply(rows, "prepare-flow-fetch")) == {"status": "prepared"}
                    and PREPARE not in tools, "Acquisition leaked data or failed to stage the exact library")
            return [call("prepare-flow-conflict", PREPARE, DEPENDENCY_ARGS)]
        if step == 6:
            require(json.loads(status_reply(rows, "prepare-flow-conflict")) == {"status": "conflict"},
                    "The prepared library could be acquired again")
            return [call("prepare-flow-available", LIST, REQUIREMENT)]
        if step == 7:
            manifest = json.loads(status_reply(rows, "prepare-flow-available"))
            require(manifest["requirement"]["status"] == "available"
                    and manifest["versions"][DEPENDENCY] == DEPENDENCY_VERSION
                    and manifest["prepared"]["path"] == resources.MOUNT, "The exact prepared utility was not listed")
            return [call("prepare-flow-input", "list_file_references")]
        if step == 8:
            input_id = json.loads(status_reply(rows, "prepare-flow-input"))["entries"][0]["id"]
            require(tools[RUN]["parameters"]["properties"]["dependency_id"]["enum"] == [DEPENDENCY],
                    "Run was not bound to the prepared library")
            return [proposal("prepare-flow-run", input_id, RESOURCE_PROGRAM, dependency=True)]
        if step == 9:
            receipt = json.loads(status_reply(rows, "prepare-flow-run"))
            require(receipt["status"] == "completed" and set(receipt) == {"job_id", "status"},
                    "The isolated job did not use the acquired library or was disclosed without Share")
            return [call("prepare-flow-share", INSPECT, {"job_id": receipt["job_id"], "action": "share"})]
        require(step == 10 and json.loads(status_reply(rows, "prepare-flow-share"))["status"] == "shared",
                "Prepared job did not reach exact Share")
        return "Used the reviewed dependency."

    def prepare_control(self, case, step, rows, tools):
        expected = PREPARE_CASES[case]
        fallback = case in ("prepare-decline", "prepare-offline")
        if case == "prepare-incompatible":
            require(PREPARE not in tools, "An incompatible dependency was advertised")
            if step == 0:
                return [call(case + "-list", LIST, REQUIREMENT)]
            if step == 1:
                requirement = json.loads(status_reply(rows, case + "-list"))["requirement"]
                require(requirement["status"] == "missing" and requirement["acquisition"] == expected
                        and requirement["alternative"]["utility"] == "awk", "An incompatible artifact hid the alternate route")
                return [call(case + "-fetch", PREPARE, DEPENDENCY_ARGS)]
            require(json.loads(status_reply(rows, case + "-fetch")) == {"status": expected}, "Wrong pinned runtime could prepare the dependency")
            return "Kept the existing tools."
        if step == 0:
            require(PREPARE in tools and DOCS not in tools, "Wrong acquisition or documentation authority")
            self.support.mode["dependency"] = case
            return [call(case + "-fetch", PREPARE, DEPENDENCY_ARGS)]
        if step == 1:
            require(expected and json.loads(status_reply(rows, case + "-fetch")) == {"status": expected},
                    f"Unexpected acquisition decision for {case}")
            if fallback:
                return [call(case + "-list", LIST, REQUIREMENT)]
            if case in ("prepare-tamper", "prepare-mount-tamper"):
                return [call(case + "-input", "list_file_references")]
            return "No library published."
        if fallback and step == 2:
            requirement = json.loads(status_reply(rows, case + "-list"))["requirement"]
            require(requirement["status"] == "missing" and requirement["acquisition"] == expected
                    and requirement["alternative"]["utility"] == "awk", "The alternate route became unusable")
            return [call(case + "-input", "list_file_references")]
        if step == (3 if fallback else 2):
            input_id = json.loads(status_reply(rows, case + "-input"))["entries"][0]["id"]
            return [proposal(case + "-run", input_id, SUCCESS if fallback else RESOURCE_PROGRAM, dependency=not fallback)]
        result = status_reply(rows, case + "-run")
        if case == "prepare-tamper":
            require("Use the offered runtime" in result, "The tampered archive became a Run input")
        elif case == "prepare-mount-tamper":
            require("No job was started" in result, "Tampering after preparation reached a guest")
        else:
            require(json.loads(result)["status"] == "completed", "The already approved alternative failed")
        return "Finished the acquisition control."

    def documentation_control(self, case, step, rows, tools):
        expected = DOC_CASES[case]
        if step == 0:
            require(PREPARE not in tools and (DOCS in tools) == (expected != "unavailable"),
                    "The documentation policy exposed other authority")
            self.support.mode["documentation"] = case
            return [call(case + "-lookup", DOCS, QUERY)]
        receipt = status_reply(rows, case + "-lookup")
        if expected == "unavailable":
            require("unavailable" in receipt, "Documentation was not independently enabled")
        else:
            require(expected and json.loads(receipt) == {"status": expected}, "Unapproved documentation reached the model")
        return "No documentation disclosed."


@contextmanager
def fixture_peer(peer):
    errors = []

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_args):
            pass

        def do_POST(self):
            try:
                require(self.path == "/v1/chat/completions" and self.headers.get("Authorization") is None,
                        "Unexpected offline endpoint or credentials")
                length = int(self.headers["Content-Length"])
                require(0 < length <= 16 * 1024**2, "Oversized request")
                raw = self.rfile.read(length)
                require(len(raw) == length, "Incomplete request body")
                reply = peer.verify(json.loads(raw), raw)
                if reply == 503:
                    self.send_error(503, "GA4_PRIVATE_HTTP_ECHO")
                    return
                if isinstance(reply, list):
                    delta = {"tool_calls": [{"index": index, **item} for index, item in enumerate(reply)]}
                    reason = "tool_calls"
                else:
                    delta, reason = {"content": reply}, "stop"
                packet = json.dumps({"choices": [{"delta": delta, "finish_reason": reason}]})
                data = ("data: " + packet + "\n\ndata: [DONE]\n\n").encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
            except (OSError, ValueError, KeyError, RuntimeError) as error:
                errors.append(str(error))
                self.close_connection = True

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield server.server_port
        finally:
            server.shutdown()
            thread.join(timeout=2)
        require(not errors, f"Loopback peer failed: {errors}")


class ResourcePeers:
    def __init__(self, archive, cancel_marker):
        self.archive = archive
        self.cancel_marker = cancel_marker
        self.mode = {}
        self.hits = Counter()
        self.ports = {}
        self.errors = []

    def handler(self, kind):
        fixture = self
        route = resources.ROUTES[kind]

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_args):
                pass

            def do_GET(self):
                mode = fixture.mode.get(kind)
                fixture.hits[kind, mode] += 1
                try:
                    require(self.path == route.target and dict(self.headers) == {
                        "Host": f"{route.host}:{fixture.ports[kind]}",
                        "Accept-Encoding": "identity", "Accept": route.content_type, "Connection": "close",
                    }, "The resource GET carried unexpected routing, query, or private headers")
                    if mode in ("docs-timeout", "prepare-cancel"):
                        if mode == "prepare-cancel":
                            fixture.cancel_marker.touch()
                        time.sleep(2 * resources.FETCH_SECONDS)
                        return
                    if mode == "docs-redirect":
                        self.send_response(302)
                        self.send_header("Location", f"http://127.0.0.1:{fixture.ports['dependency']}/redirect-canary")
                        self.end_headers()
                        return
                    body = fixture.archive if kind == "dependency" else DOC_TEXT.encode("utf-8")
                    if mode == "prepare-tamper":
                        body = body[:-1] + bytes([body[-1] ^ 1])
                    elif mode == "docs-oversize":
                        body = b"x" * (route.limit + 1)
                    self.send_response(200)
                    self.send_header("Content-Type", route.content_type)
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
                except (OSError, ProofError) as error:
                    fixture.errors.append(str(error))

        return Handler


@contextmanager
def support_peers(scope, archive):
    with ExitStack() as stack:
        cancel_marker = scope.root / "resource-get-observed"
        cancel_marker.unlink(missing_ok=True)
        peers = ResourcePeers(archive, cancel_marker)
        threads = []
        offline = stack.enter_context(socket.socket(socket.AF_INET))
        offline.bind(("127.0.0.1", 0))  # Connection refusal without any fallback or port reassignment.
        unexpected = stack.enter_context(ThreadingHTTPServer(("192.0.2.1", 0), peers.handler("documentation")))
        # An actual listener is reachable at the unapproved port; the broker
        # must not try it, even if the review is supplied with that destination.
        thread = threading.Thread(target=unexpected.serve_forever, daemon=True)
        thread.start()
        threads.append((unexpected, thread))
        for kind, route in resources.ROUTES.items():
            server = stack.enter_context(ThreadingHTTPServer((route.host, 0), peers.handler(kind)))
            peers.ports[kind] = server.server_port
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            threads.append((server, thread))
        try:
            yield peers, offline.getsockname()[1], unexpected.server_port
        finally:
            for server, thread in threads:
                server.shutdown()
                thread.join(timeout=2)
            require(not peers.errors, f"Synthetic resource peer failed: {peers.errors}")


def workflow_settings(scope, previews=False):
    from fixtures.isolated_runner_fixture import PREVIEW_TOOLS
    from isolated_runner_test import run
    report = run(scope, Job(probe="preview-tools" if previews else "tools"), writes_output=True)
    require(report["tools"] == list(PREVIEW_TOOLS if previews else SCRIPT_TOOLS), "The confined runtime does not have the required tools")
    version = run(scope, Job(probe="version"), writes_output=True)
    require(version["version"], "The confined runtime did not report a version")
    identities = (scope.launcher_hash, scope.probe_hash, digest(seccomp_filter(script=True)), RUNTIME)
    if previews:
        identities += ("preview-v1",)
    pin = digest("\n".join(identities).encode("ascii"))
    (scope.root / "workflow-v1").write_text(pin, encoding="ascii")
    return {"runner": pin, "root": str(scope.root), "cgroup": str(scope.cgroup), "launcher": scope.launcher_hash,
            "busybox": scope.probe_hash, "program": scope.program_hash, "tools": report["tools"],
            "versions": dict.fromkeys(report["tools"], version["version"]), "previews": previews}


def exercise_workflow(scope, binaries):
    from isolated_runner_test import reaped_orphans, wait_no_job
    settings = workflow_settings(scope)
    library = Path(__file__).with_name("fixtures").joinpath("isolated_recording_summary.awk").read_bytes()
    archive = resources.archive_for(library)
    require(resources.decode_archive(archive, resources.PINS, settings["versions"]) == ("prepared", library),
            "The synthetic archive or its runtime dependency does not match the independent pins")
    runner = Path(__file__).with_name("run_editor_test.py")
    counts = {"compose": 11, "plan": 5, "race": 3, "decline-run": 3, "decline-share": 4, "late-share": 3,
              "network": 3, "resume": 1, "follow-up": 2, "timeout": 3, "stop": 2, "invalid-artifact": 4, "mixed": 3,
              "prepare-flow": 11, "prepare-decline": 5, "prepare-offline": 5, "prepare-tamper": 4, "prepare-stale": 2,
              "prepare-cancel": 1, "prepare-commit-revoke": 2, "prepare-mount-tamper": 4, "support-mixed": 2,
              "draft-after-decline": 1, "draft-after-offline": 1, "prepare-incompatible": 3,
              **{case: 2 if outcome else 1 for case, outcome in DOC_CASES.items()}}
    resource_hits = {("dependency", case): 1 for case in
                     ("prepare-flow", "prepare-tamper", "prepare-cancel", "prepare-commit-revoke", "prepare-mount-tamper")}
    resource_hits.update({("documentation", case): 1 for case in
                          ("prepare-flow", "docs-redirect", "docs-oversize", "docs-timeout", "docs-guard")})
    for binary in binaries:
        with support_peers(scope, archive) as (support, offline_port, unexpected_port), ExitStack() as handlers:
            settings = {**settings, "ports": support.ports, "resources": resources.catalog(support.ports),
                        "offline_port": offline_port, "offline_url": resources.approved_url("dependency", offline_port),
                        "unapproved_docs_url": resources.approved_url("documentation", unexpected_port),
                        "cancel_marker": str(support.cancel_marker)}
            peer = Peer(settings, support, library)
            port = handlers.enter_context(fixture_peer(peer))
            env = {**os.environ, "ORCA_ISOLATED_WORKFLOW": json.dumps(settings),
                   "ORCA_ISOLATED_PEER": f"http://127.0.0.1:{port}/v1", "GODOT_SILENCE_ROOT_WARNING": "1"}
            run_result = subprocess.run([sys.executable, "-B", str(runner), "isolated_workflow_editor_test.gd",
                                          "--godot", str(binary), "--temp-parent", str(scope.root)], env=env, timeout=110)
        require(run_result.returncode == 0, "Integrated offline editor failed")
        require(peer.counts == counts, f"Unexpected request/retry counts: {peer.counts}")
        require(support.hits == resource_hits, f"Unexpected resource GET/no-contact counts: {support.hits}")
        wait_no_job(scope, time.monotonic() + 2)
        reaped_orphans()
        require((scope.root / "events.orcarec").read_bytes() == RECORDING, "Original fixture changed")
        print(f"PASS offline loopback workflow with {binary.name}: {len(peer.requests)} serialized bodies; "
               f"{sum(support.hits.values())} policy-bound resource GETs; exact pairing, "
               "no replay or remaining job", flush=True)
