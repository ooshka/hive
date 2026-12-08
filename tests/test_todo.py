import unittest

from hivelib.todo import parse_shorthand


class ParseShorthandTests(unittest.TestCase):
    def test_add(self):
        self.assertEqual(parse_shorthand("+1 fix the agent pool"),
                         ["add", "fix the agent pool", "--priority", "p1"])

    def test_done(self):
        self.assertEqual(parse_shorthand("- 7"), ["done", "7"])
        self.assertEqual(parse_shorthand("-7"), ["done", "7"])

    def test_priority(self):
        self.assertEqual(parse_shorthand("12 p3"), ["edit", "12", "--priority", "p3"])

    def test_everything_else_goes_to_model(self):
        for line in ["+4 nope", "+ no priority", "- the nexus one", "done 7",
                     "7 p1 and put it first", "bump 3 to p1", "+1"]:
            self.assertIsNone(parse_shorthand(line), line)


if __name__ == "__main__":
    unittest.main()
