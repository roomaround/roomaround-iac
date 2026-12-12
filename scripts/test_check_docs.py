# Wiki와 계획 검사가 브랜치 오류와 실제 미완료 항목을 구분하는지 검증한다.
import unittest
from unittest.mock import patch

from check_docs import REPO, ROOT, check_links, check_plan, require


class DocumentChecks(unittest.TestCase):
    def test_wiki_uses_develop(self):
        home = ROOT / "docs/wiki/Home.md"
        pages = ROOT / "pages"
        for link in ("[원본](" + REPO + "/blob/main/README.md)", "[spec]: missing.md"):
            with self.subTest(link=link), self.assertRaises(ValueError):
                check_links(home, link, pages)
        check_links(home, f"[원본]({REPO}/blob/develop/README.md)", pages)

    def test_task_links(self):
        guide = ROOT / "docs/tasks/README.md"
        check_links(guide, "[안내](<../../README.md>)", ROOT / "pages")
        with self.assertRaises(ValueError):
            check_links(guide, f"[문서]({REPO}/blob/main/missing.md)", ROOT / "pages")

    def test_shorter_constraint_does_not_match_old_guide(self):
        with patch("pathlib.Path.read_text", return_value="`Terraform >= 1.14.0, < 2.0.0`"):
            with self.assertRaisesRegex(ValueError, "README.md"):
                require("README.md", "`Terraform >= 1.14.0`")

    def test_reference_on_next_line(self):
        with self.assertRaisesRegex(ValueError, "missing.md"):
            check_links(ROOT / "README.md", "[spec]:\n missing.md", ROOT / "pages")

    def test_quote_and_fence_boundaries(self):
        path = ROOT / "docs/tasks/42/plan.md"
        status = "상태: 완료 · 갱신: 2026-12-12\n"
        check_plan(path, status + "```md\n> ```\n- [ ] 예시\n```")
        for example in ("> ```md\n> 예시", "```sample```"):
            with self.subTest(example=example), self.assertRaisesRegex(ValueError, "미완료"):
                check_plan(path, status + example + "\n- [ ] 실제 작업")

    def test_completed_plan(self):
        path = ROOT / "docs/tasks/42/plan.md"
        status = "상태: 완료 · 갱신: 2026-12-12\n"
        check_plan(path, status + "```md\n- [ ] 예시\n```")
        check_plan(path, status + "````md\n```md\n- [ ] 예시\n```\n````")
        for item in ("> - [ ] 작업", "  - [ ] 작업", "* [ ] 작업", "1. [ ] 작업"):
            with self.subTest(item=item), self.assertRaises(ValueError):
                check_plan(path, status + item)


if __name__ == "__main__":
    unittest.main()
