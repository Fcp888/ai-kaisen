"""清理 Fcp888/ai-kaisen 的旧发布。默认只预览，草稿不占保留名额。"""

import argparse
from dataclasses import dataclass
from datetime import datetime
from http.client import HTTPException
import json
import os
import subprocess
import sys
from urllib.error import HTTPError
from urllib.parse import quote, urlsplit
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener


REPO = "Fcp888/ai-kaisen"
API = f"https://api.github.com/repos/{REPO}"


class Stop(RuntimeError):
    """仅包含可安全显示的诊断。"""


def credential():
    result = subprocess.run(
        ["git", "credential", "fill"],
        input=b"protocol=https\nhost=github.com\n\n",
        capture_output=True, timeout=30,
        env=dict(os.environ, GIT_TERMINAL_PROMPT="0", GCM_INTERACTIVE="never"),
    )
    for line in result.stdout.splitlines():
        key, _, value = line.partition(b"=")
        if not result.returncode and key == b"password" and value and all(32 < c < 127 for c in value):
            return value.decode("ascii")
    raise Stop("未取得 github.com 的 Git 凭据，请检查凭据管理器。")


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class GitHub:
    def __init__(self, proxy):
        handler = ProxyHandler({"https": proxy}) if proxy else ProxyHandler()
        self.opener = build_opener(handler, NoRedirect())
        self.token = credential()

    def request(self, method, path):
        req = Request(API + path, method=method, headers={
            "Accept": "application/vnd.github+json",
            "Authorization": "Bearer " + self.token,
            "User-Agent": "ai-kaisen-release-pruner",
        })
        try:
            with self.opener.open(req, timeout=30) as response:
                if method == "GET" and response.status == 200:
                    return json.load(response)
                if method == "DELETE" and response.status == 204:
                    return
                raise Stop(f"{method} 返回意外状态 {response.status}。")
        except HTTPError as exc:
            raise Stop(f"GitHub {method} 失败，HTTP {exc.code}。") from None


@dataclass(frozen=True)
class Release:
    id: int
    tag: str
    draft: bool
    date: datetime | None


def parse(row):
    if not isinstance(row, dict):
        raise Stop("发布列表格式异常。")
    rid, draft, tag = row.get("id"), row.get("draft"), row.get("tag_name")
    if type(rid) is not int or rid <= 0 or type(draft) is not bool:
        raise Stop("发布 ID 或草稿状态异常。")
    if draft and tag is None:
        tag = ""
    if not isinstance(tag, str) or not tag.isprintable() or (not draft and not tag.strip()):
        raise Stop("发布标签异常。")
    date = None
    if not draft:
        stamp = row.get("published_at") or row.get("created_at")
        if not isinstance(stamp, str):
            raise Stop("缺少发布时间。")
        date = datetime.fromisoformat(stamp.replace("Z", "+00:00"))
        if date.tzinfo is None:
            raise Stop("发布时间缺少时区。")
    return Release(rid, tag, draft, date)


def snapshot(api):
    releases = {}
    page = 1
    while True:
        rows = api.request("GET", f"/releases?per_page=100&page={page}")
        if not isinstance(rows, list) or len(rows) > 100:
            raise Stop("分页数据异常。")
        for row in rows:
            release = parse(row)
            if release.id in releases:
                raise Stop("分页出现重复 ID，请重新预览。")
            releases[release.id] = release
        if len(rows) < 100:
            return releases
        page += 1


def prune(api, keep, apply, delete_tags):
    if keep < 1:
        raise Stop("至少保留一个发布。")
    expected = snapshot(api)
    published = sorted((r for r in expected.values() if not r.draft),
                       key=lambda r: (r.date, r.id), reverse=True)
    old = published[keep:]
    print(REPO, "执行" if apply else "预览", f"已发布 {len(published)}，"
          f"保护草稿 {len(expected) - len(published)}，计划删除 {len(old)}")
    tags = set()
    for i, r in enumerate(published):
        action = "保留" if i < keep else "删除发布"
        if i >= keep and delete_tags:
            if sum(other.tag == r.tag for other in expected.values()) == 1:
                if any(part in ("", ".", "..") for part in r.tag.split("/")):
                    raise Stop("标签路径异常。")
                tags.add(r.tag)
                action += "及标签"
            else:
                action += "，保护共享标签"
        print(action, r.id, r.date.isoformat(), repr(r.tag).replace(api.token, "***"))
    if not apply:
        return

    # 从最旧开始。若有并发发布、撤回或标签变动，停止执行过期计划。
    for r in reversed(old):
        if snapshot(api) != expected:
            raise Stop("发布列表发生变化，请重新预览。")
        api.request("DELETE", f"/releases/{r.id}")
        del expected[r.id]
        print("已删除发布", r.id, flush=True)
        if r.tag in tags:
            if snapshot(api) != expected:
                raise Stop("发布列表发生变化，已停止删除标签。")
            api.request("DELETE", "/git/refs/tags/" + quote(r.tag, safe="/"))
            print("已删除对应远端标签", r.id, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--keep", type=int, default=3, help="保留最新 N 个发布，含预发布，默认 3")
    parser.add_argument("--proxy", help="例如 http://127.0.0.1:7897")
    parser.add_argument("--delete-tags", action="store_true", help="同时删除对应的非共享远端标签")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true", help="只预览（默认）")
    mode.add_argument("--apply", action="store_true", help="实际执行删除，无法撤销")
    args = parser.parse_args()
    if args.keep < 1:
        parser.error("--keep 必须为正整数")
    try:
        if args.proxy is not None:
            url = urlsplit(args.proxy)
            if url.scheme not in ("http", "https") or not url.hostname:
                raise Stop("代理地址无效。")
        prune(GitHub(args.proxy), args.keep, args.apply, args.delete_tags)
    except Stop as exc:
        print("已停止。", exc, file=sys.stderr)
        return 1
    except (OSError, ValueError, subprocess.SubprocessError, HTTPException):
        # 原始异常、响应正文和 Git 输出都可能带有敏感信息。
        print("已停止。请检查 Git 凭据、代理连接与 API 响应，并重新预览。", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
