require "minitest/autorun"
require "fileutils"
require "json"
require "open3"
require "tmpdir"

ROOT =File.expand_path("../../..", __dir__)
PLUGIN = File.join(ROOT, "plugins", "cadre")
DOWNLOAD = 'curl -fsSL https://github.com/cadreapp/cadre_cli/releases/latest/download/cadre_$(uname -s)_$(uname -m).tar.gz | tar -xz -C ~/.local/bin cadre'

module Sections
  # The text under a heading, up to the next heading of the same level or above.
  def section(text, heading)
    level = heading[/\A#+/].length
    text[/^#{Regexp.escape(heading)}\n(.*?)(?=^\#{1,#{level}} |\z)/m, 1] or flunk("no section #{heading}")
  end
end

class ManifestTest < Minitest::Test
  def manifest = JSON.parse(File.read(File.join(PLUGIN, ".claude-plugin", "plugin.json")))
  def marketplace = JSON.parse(File.read(File.join(ROOT, ".claude-plugin", "marketplace.json")))
  def entry = marketplace.fetch("plugins").find { |plugin| plugin["name"] == "cadre" }

  def test_plugin_depends_on_superpowers_alone
    assert_equal "cadre", manifest["name"]
    assert_equal ["superpowers@claude-plugins-official"], manifest["dependencies"]
    assert_equal ["claude-plugins-official"], marketplace["allowCrossMarketplaceDependenciesOn"]
  end

  def test_manifests_name_colette_only_as_the_author
    refute_match(/colette/i, JSON.generate(manifest.except("author")))
    refute_match(/colette/i, JSON.generate(marketplace.merge("plugins" => marketplace["plugins"].map { |plugin| plugin.except("author") })))
  end

  def test_readme_installs_cadre_with_superpowers
    readme = File.read(File.join(ROOT, "README.md"))
    install = "/plugin marketplace add anthropics/claude-plugins-official\n/plugin marketplace add cadreapp/cadre_marketplace\n/plugin install cadre@cadre"
    [install, "installs `superpowers` from `claude-plugins-official` with it"].each { |text| assert_includes readme, text }
    assert_includes readme.sub(/^- \*\*cadre\*\* — .*$/, ""), "cadre's skills need superpowers 7.0 or later"
    refute_includes readme, "needs no other plugin"
    refute_includes readme, "without it cadre fails to load"
    assert_includes readme, "[Cadre](https://www.usecadre.app)"
    refute_match(/colette|fly\.dev/i, readme)
  end

  def test_marketplace_is_cadre_and_links_its_repo
    assert_equal "cadre", marketplace["name"]
    assert_equal "https://github.com/cadreapp/cadre_marketplace", manifest["repository"]
  end

  # No place in the list is pinned: the marketplace lists other plugins too.
  def test_marketplace_lists_cadre_at_the_plugin_version
    assert_equal "./plugins/cadre", entry["source"]
    assert_equal "0.54.1", manifest["version"]
    assert_equal manifest["version"], entry["version"]
  end

  def test_descriptions_match
    refute_empty manifest["description"]
    assert_equal manifest["description"], entry["description"]
    assert manifest["description"].start_with?("Run Cadre from Claude Code: "), manifest["description"]
  end

  def test_readme_leaves_the_release_steps_to_agents_md
    readme = File.read(File.join(ROOT, "README.md"))
    assert_includes readme, "To release a plugin, follow \"Release\" in [AGENTS.md](AGENTS.md)."
    refute_includes readme, "bumping its version"
  end

  def test_readme_leaves_the_checks_to_agents_md
    readme = File.read(File.join(ROOT, "README.md"))
    assert_includes readme, "To run the checks, follow \"Checks\" in [AGENTS.md](AGENTS.md)."
    refute_includes readme, "ruby plugins/cadre/test/plugin_test.rb"
  end

  def test_readme_lists_cadre
    assert_match(/^- \*\*cadre\*\* — /, File.read(File.join(ROOT, "README.md")))
  end

  def test_readme_sums_cadre_up_and_links_its_skill
    bullet = File.read(File.join(ROOT, "README.md"))[/^- \*\*cadre\*\* — .*?(?=^- \*\*|^#|\z)/m]
    assert_equal "- **cadre** \u2014 runs Cadre from Claude Code: it starts milestones and links their pull requests, connects repos to where they deploy or release, deploys them and writes Skills tables. [`cadre:brainstorming`](plugins/cadre/skills/brainstorming/SKILL.md) brainstorms a feature into a Cadre project; [`cadre:writing-plans`](plugins/cadre/skills/writing-plans/SKILL.md) plans a milestone's pull request; [`cadre:pr-description`](plugins/cadre/skills/pr-description/SKILL.md) sets the standard for PR descriptions. It installs the `cadre` CLI and signs you in; cadre installs `superpowers` from `claude-plugins-official` with it. [The skill](plugins/cadre/skills/cadre/SKILL.md).", bullet.strip
    assert_operator bullet.split.size, :<=, 70
  end

  # The hooks write files that nobody asked for by name, so whoever installs the plugins reads it first.
  def test_readme_says_what_is_recorded_and_where
    plugins = File.read(File.join(ROOT, "README.md"))[/^## Plugins\n(.*?)(?=^## )/m, 1]
    assert_includes plugins, "\n\nOn a milestone's branch, cadre records which skills load, and engineering-review records whether a review found each one followed. Both records stay on your computer.\n"
  end

  def agents_md = File.read(File.join(ROOT, "AGENTS.md"))

  def test_agents_md_names_the_checks_the_release_and_which_skill_wins
    ["`LANG=en_US.UTF-8 ruby plugins/cadre/test/plugin_test.rb`", "invalid byte sequence in US-ASCII",
     "change the test first, watch it go red, then the text", "`test_marketplace_lists_cadre_at_the_plugin_version`",
     "`python3 -m unittest discover -s plugins/engineering-review/scripts -p 'test_*.py'`",
     "`python3 plugins/engineering-review/scripts/check_plugin.py plugin plugins/engineering-review`",
     "`ruby test/check_version_bumps_test.rb`", "bumps that plugin's version",
     "`mattpocock-skills:writing-for-agents` wins", "starts with `Cadre`",
     "enable its plugin under `enabledPlugins` in `.claude/settings.json`"].each { |text| assert_includes agents_md, text }
    assert_includes ManifestTest.public_instance_methods, :test_marketplace_lists_cadre_at_the_plugin_version
    refute_includes agents_md, "Rules for any agent"
    assert_match(/^The cadre skill's description starts with `Cadre`\.$/, agents_md)
    refute_includes agents_md, "wins, and the skill's description"
  end

  def test_agents_md_skills_table_has_no_problems
    out, status = Open3.capture2("ruby", File.join(PLUGIN, "skills", "cadre", "skills_table.rb"), ROOT)
    assert status.success?, out
    result = JSON.parse(out)
    assert result["table"]
    assert result["imports_agents_md"]
    assert_equal [], result["rows"].flat_map { |row| row["problems"] }
    assert_equal [], result["unlisted"]
  end
end

class SkillTest < Minitest::Test
  FEATURE_LINE = %q{> Tracked in Cadre as `<slug>`. Implement each increment with the `cadre:cadre` skill ("start milestone <slug>/<i>"), which plans it and links its pull request to its milestone.}
  MILESTONE_LINE = %q{> Tracked in Cadre as `<slug>/<n>`. Implement it with the `cadre:cadre` skill ("start milestone <slug>/<n>"), which plans it and links its pull request to the milestone.}
  PLAN_LINE = %q{> **Tracked in Cadre as `<slug>/<n>`.** REQUIRED SKILL: use `cadre:cadre` while implementing this plan. Its pull request's description has the line `Cadre: <slug>/<n>`.}
  KEY_LINE = "Your key for <slug> is no longer valid. Run cadre login --org <slug>, or cadre logout --org <slug> to drop it."
  TOKEN_GUARDRAIL = "You never see or carry a token, a key or a key file: when the person offers one in chat, leave it unused and send them to its command above, in their own terminal."
  SKILL_DIR = File.join(PLUGIN, "skills", "cadre")
  BRANCHES = %w[project.md milestone.md connect.md deploy.md release.md skills.md]

  def read(name) = File.read(File.join(SKILL_DIR, name))
  def skill = read("SKILL.md")
  def project = read("project.md")
  def milestone = read("milestone.md")
  def connect = read("connect.md")
  def deploy = read("deploy.md")
  def release = read("release.md")
  def code_host = read("code-host.md")
  def everything = ["SKILL.md", "code-host.md", *BRANCHES].map { |name| read(name) }.join("\n")
  def skill_files = Dir[File.join(PLUGIN, "skills", "**", "*")].select { |path| File.file?(path) }

  include Sections

  def frontmatter = skill[/\A---\n(.*?)\n---\n/m, 1]
  def description = frontmatter[/^description: (.*)$/, 1]

  # SKILL.md: what every branch needs, and the router.

  def test_the_description_names_renaming
    assert_includes description, "rename its app"
  end

  def test_frontmatter_has_only_name_and_description
    assert_match(/^name: cadre$/, frontmatter)
    assert_equal %w[description name], frontmatter.lines.map { |line| line[/\A(\w+):/, 1] }.compact.sort
    assert_operator description.length, :<=, 1024
    assert_match(/Use when/, description)
  end

  # claude.ai drops angle brackets from a stored description and refuses to sync it.
  def test_the_description_has_no_angle_brackets
    refute_match(/[<>]/, description)
  end

  def test_the_description_starts_with_cadre_and_stays_short
    assert description.start_with?("Cadre"), description
    assert_operator description.split.size, :<=, 100
  end

  def test_the_description_has_a_trigger_for_every_branch
    { "project.md" => "create, read, change or drop a Cadre project, milestone or spec",
      "milestone.md" => "start a milestone (\"start milestone slug/n\")",
      "connect.md" => "connect a repo or mobile app to where it deploys or releases",
      "deploy.md" => "deploy a Fly or Vercel repo",
      "release.md" => "release or tag a mobile build",
      "skills.md" => "write a repo's Skills table",
      "SKILL.md" => "sign in to Cadre" }.each { |branch, text| assert_includes description, text, branch }
    assert_includes description, "what can deploy or what's next on a Cadre project"
    assert_includes description, "draw its design canvas"
  end

  def test_the_opening_says_what_cadre_is_and_nothing_a_branch_says
    ["You register a project there", "brainstorm it with the person first"].each { |text| refute_includes skill, text }
  end

  def test_a_skills_table_request_skips_the_cli_steps
    assert_includes skill[/\A.*?(?=^## Before you start)/m], "To write a repo's Skills table, go straight to [skills.md](skills.md): it runs no `cadre` command."
  end

  def router = section(skill, "## What to read next")

  def router_line(name) = router.lines.find { |line| line.include?("[#{name}]") }

  def test_the_router_names_every_branch_a_file_handles
    ["drop (archive) or bring back a project"].each { |text| assert_includes router_line("project.md"), text }
    ["remove an app", "rename an app", "or one that reports its own deploys", "record a host cadre can't read", "its mobile app's stores or its releases"].each { |text| assert_includes router_line("connect.md"), text }
  end

  def test_the_router_names_every_file_and_every_file_it_names_exists
    linked = router.scan(/\]\(([^)]+)\)/).flatten
    assert_equal BRANCHES, linked
    linked.each { |name| assert File.file?(File.join(SKILL_DIR, name)), name }
    (Dir.children(SKILL_DIR) - ["SKILL.md"]).each { |name| assert_includes router, name }
  end

  def test_every_link_between_skill_files_leads_to_a_file
    skill_files.select { |path| path.end_with?(".md") }.each do |path|
      File.read(path).gsub(/!\[[^\]]*\]\([^)]*\)/, "").scan(/\]\(([^):]+)\)/).flatten.each do |target|
        assert File.file?(File.join(File.dirname(path), target)), "#{File.basename(path)} links #{target}"
      end
    end
  end

  def test_skill_md_keeps_what_every_branch_needs_and_routes_the_rest
    assert_equal ["## Before you start", "## Install or update the CLI", "## Sign in", "## What to read next"], skill.scan(/^## .*$/)
    assert_operator skill.split.size, :<, 1000
    { project => ["## Create a project", "## Write a milestone's spec", "## Link a milestone to its design",
                  "## Update a milestone's spec", "## Change a project", "## Limits"],
      milestone => ["## Start a milestone", "## Track a milestone's implementation", "## Link a pull request by hand"],
      connect => ["## A Fly app", "## A Vercel app", "## A mobile app", "## Releases on the code host", "## An app that reports its own deploys", "## Any other host", "## Remove an app", "## Rename an app"],
      deploy => ["# Deploy a repo", "## What can deploy, and what's next", "## Tick a Before deploying item", "## Open Deploy in the right folder"],
      release => ["# Release a mobile build", "## A build's tag", "## Release a build", "## Tag a build cadre shows untagged"] }.each do |text, headings|
      headings.each { |heading| assert_match(/^#{Regexp.escape(heading)}$/, text) }
    end
  end

  def install_section = section(skill, "## Install or update the CLI")

  def test_it_installs_a_missing_cli_and_upgrades_an_old_one
    ["When the command is missing, download it.", "below `0.36.0`", "run `cadre upgrade`: it prints `Upgraded cadre from <old> to <new>.` When it fails, download it."].each { |text| assert_includes install_section, text }
    ["0.1.0", "below `0.34.1`", "below `0.31.0`", "below `0.23.0`", "below `0.21.0`", "below `0.19.0`", "below `0.18.0`", "below `0.17.0`", "below `0.16.0`", "below `0.15.0`", "below `0.14.0`", "below `0.13.0`", "below `0.12.0`", "below `0.11.0`", "below `0.2.0`", "below `0.3.0`", "below `0.4.0`", "below `0.5.0`", "below `0.6.0`", "below `0.7.0`", "below `0.8.0`"].each { |text| refute_includes everything, text }
  end

  # The release is public: the download needs no account anywhere, and a new computer has no ~/.local/bin yet.
  def test_there_is_one_download_command
    assert_includes install_section, "mkdir -p ~/.local/bin\n#{DOWNLOAD}\n"
    assert_includes install_section, "When the download fails, tell the person what it printed, and stop."
    assert_equal 1, skill_files.sum { |path| File.read(path).scan("releases/latest/download").size }
    skill_files.each { |path| refute_includes File.read(path), "gh release download", path }
  end

  def test_nothing_is_asked_of_github_before_the_first_command
    before = section(skill, "## Before you start")
    assert before.strip.start_with?("The session's organization is"), before
    refute_includes skill, "gh auth"
  end

  # Both paths, upgrade and download, end on the same check, so it comes after them all.
  def test_every_install_path_ends_on_one_version_check
    check = "After a download or an upgrade, run `cadre version` again. When the command is missing, `~/.local/bin` is not on the person's `PATH`: tell them to add it, and stop."
    assert_equal 1, install_section.scan(check).size
    assert_operator install_section.index(DOWNLOAD), :<, install_section.index(check)
    assert install_section.rstrip.end_with?(check), "the version check ends the section"
  end

  def sign_in = section(skill, "## Sign in")

  def test_it_signs_in_to_an_organization_and_never_asks_for_a_url
    ["`Your login to <url> no longer works. Run cadre login.`: run the command the line names:",
     "Run `cadre login --org <slug>` only when the person, a launch prompt or a `cadre` line names the organization, and never ask for a URL.",
     "pick the organization if the page asks"].each { |text| assert_includes sign_in, text }
    ["Ask the person for their Cadre URL", "The URL comes from the person alone", "--url"].each { |text| refute_includes everything, text }
    refute_match(/colette-cadre\.fly\.dev|CADRE_URL/, everything)
  end

  def test_it_runs_the_login_in_the_background_and_relays_the_code
    ["Run it in the background (Bash `run_in_background`)", "waits up to 10 minutes",
     "Opening <uri> in your browser.", "Check that the page shows this code: <code>"].each { |text| assert_includes sign_in, text }
    refute_includes sign_in, "600000"
  end

  def test_any_other_sign_in_output_is_relayed_and_stops
    assert_includes sign_in, "- Any other output from `cadre whoami` or `cadre login`: tell the person what it printed, and stop."
  end

  def test_it_uses_the_cli_copy
    ["Run `cadre whoami --json`, with `--org <slug>` once the session has an organization.", "exit code is 0 and the JSON holds an `email`",
     "Signed in to <Name> (<host>) as <email>.", "Not signed in. Run cadre login.", "No login for <slug> on this computer. Run cadre login --org <slug>.",
     "Your login to <url> no longer works. Run cadre login.", KEY_LINE, "run `cadre login --org <slug>` as above"].each { |text| assert_includes sign_in, text }
  end

  def test_it_asks_which_organization_when_the_cli_cant_tell
    ["A line ending `Add --org <slug> to say which organization.`", "run `cadre orgs --json` and ask the person which of its `logins` to use: that `organization` becomes the session's organization.",
     "that `organization` becomes the session's organization. Then start this section again."].each { |text| assert_includes sign_in, text }
    assert_includes router, %q{When a `cadre` command prints a line "Sign in" names, answer it as "Sign in" says, then run that command again.}
  end

  def test_an_old_login_cadre_cant_update_is_logged_out
    ["A line followed by `Run cadre logout to remove it.`", "tell the person the first line.",
     "After `Could not reach <url> to update your login: …`, ask them whether to try again or to drop the login, whose key stays valid on the server; otherwise drop it.",
     "To drop it, run `cadre logout` without `--org`, which refuses it.", "Then start this section again."].each { |text| assert_includes sign_in, text }
  end

  def test_a_launch_prompts_organization_is_passed_as_org
    before_you_start = section(skill, "## Before you start")
    assert_equal 1, skill.scan("for the rest of the session").size
    assert_equal 1, sign_in.scan("--org <slug>` once the session has an organization").size
    refute_includes sign_in, "when the session has an organization"
    ["`Cadre organization: <slug>.`", "a launch prompt's `Cadre organization: <slug>.` line names", "or the one the person names",
     "Pass `--org <slug>` to every `cadre` command for the rest of the session"].each { |text| assert_includes before_you_start, text }
    pointer = %q{`Cadre organization: <slug>.` line sets the session's organization, as "Before you start" in [SKILL.md](SKILL.md) says.}
    { "milestone.md" => section(milestone, "## Start a milestone"), "deploy.md" => section(deploy, "## Open Deploy in the right folder"),
      "project.md" => section(project, "## Create a project") }.each { |name, text| assert_includes text, pointer, name }
  end

  def test_a_key_that_stops_working_is_answered_once_for_every_command
    refute_includes sign_in, "later in a run"
    assert_includes router, %q{When a `cadre` command prints a line "Sign in" names, answer it as "Sign in" says, then run that command again.}
    assert_equal 1, everything.scan(KEY_LINE).size
    BRANCHES.each { |name| refute_includes read(name), "no longer valid", name }
  end

  # Any command can print it, and the router sends that line here: the key lives where the person set CADRE_API_KEY.
  def test_a_refused_environment_key_is_relayed_and_stops
    assert_includes sign_in, "- `CADRE_API_KEY is not a valid key for <slug>. …`: tell the person the line, and stop."
    assert_equal 1, everything.scan("CADRE_API_KEY is not a valid key").size
  end

  def test_it_never_asks_for_a_pasted_key
    assert_includes sign_in, "`cadre login` stores the key itself; a key made on the Keys page goes in CI or a Claude cloud environment, never in the chat."
    refute_match(/paste/i, everything)
  end

  def test_it_points_to_the_clis_help_for_flags
    assert_includes skill, "run `cadre help <command>`"
  end

  def test_an_unnamed_refusal_is_relayed_once_for_every_branch
    assert_includes router, "When `cadre` refuses with a line no file names, tell the person what it printed and stop. When that line lists the valid names, ask the person which one, and run the command again with it."
    refute_includes everything, "its message says what to do"
  end

  def test_it_leaves_what_the_clis_own_message_says_to_the_cli
    ["Try again in a minute", "try again later", "The code expired", "`platform: …`"].each { |text| refute_includes everything, text }
  end

  # project.md

  def create_section = section(project, "## Create a project")
  def write_section = section(project, "## Write a milestone's spec")
  def design_section = section(project, "## Link a milestone to its design")
  def update_section = section(project, "## Update a milestone's spec")
  def change_section = section(project, "## Change a project")
  def repos_section = section(project, "## A milestone's `repos`")
  def project_refusals = section(project, "## When `cadre` refuses")
  def limits = section(project, "## Limits")
  def example = project[/```json\n(.*?)```/m, 1]

  def test_creating_a_project_brainstorms_through_cadre_brainstorming
    assert_includes create_section, "`cadre:brainstorming`"
    refute_includes create_section, "brainstorm.md"
    refute_match(/available skills|must be installed/, everything)
  end

  def test_it_builds_from_a_spec_the_person_names
    ["one with an `## End goal` and an `## Increments` section", "the spec the person names",
     "a likely one in `docs/superpowers/specs/` once you ask and the person confirms it is this feature",
     "This step is done when you hold that spec.",
     "When there is none, or the spec the person names lacks either section or has an increment whose **Code files** line is missing or has a pull request above 15, load the `cadre:brainstorming` skill and brainstorm the feature with the person as it says, from that spec when there is one."].each { |text| assert_includes create_section, text }
  end

  def test_the_final_playback_shows_each_milestones_code_file_count
    assert_includes create_section, "a milestone's title, its repos in deploy order, its consumers, its code-file count per pull request, what it delivers and its design link"
  end

  def test_an_added_milestone_is_sized_before_it_is_added
    assert_includes change_section, %q{add one, sized first as steps 1 to 3 of "Drafting the milestones" in [the brainstorming skill](../brainstorming/SKILL.md) say, as an entry with no `number`, no `spec` and no `design_url`}
  end

  def test_it_keeps_the_home_repo_the_launch_prompt_marks
    ["`home_repo`: the repo the launch prompt's `Repos:` line marks `(home)`, or the one the person names as home.",
     "When neither names one, leave it out: Cadre takes the first repo of the first milestone.",
     "It must be one of the milestones' repos: when it is in none, ask the person which milestone changes it, or which repo is home."].each { |text| assert_includes create_section, text }
    assert_includes create_section, "Play the project's home repo and every milestone back one last time"
    assert_includes example, "\"home_repo\": \"shop-api\""
  end

  def test_it_writes_a_spec_and_draws_the_canvas_through_canvas_md
    ["\"canvas_url\"", "\"design_url\"", "\"spec\""].each { |key| assert_includes example, key }
    ["Draw the project's canvas as [canvas.md](canvas.md) says", "When no milestone has a screen, the project has no canvas"].each { |text| assert_includes create_section, text }
    ["one page per milestone", "remind the person to share", "Claude Design", "diagram"].each { |text| refute_includes create_section, text }
  end

  def test_sharing_is_confirmed_before_registering_a_canvas_the_run_created
    ["When this run created the canvas", "confirm the canvas is shared with the team", "for a new canvas, confirms it is shared",
     "the files each app's styles were read from"].each { |text| assert_includes create_section, text }
    assert_operator create_section.index("confirm the canvas is shared with the team"), :<, create_section.index("cadre project create <file> --json")
  end

  def test_a_milestone_links_the_first_board_of_its_first_row
    ["[design_link.rb](design_link.rb)", "--board <file>", "project/canvas.json", "first board of its first row",
     "earliest part page in `pages`", "the row's first 1440 board", "its phone board", "select the board", "address bar",
     "The project's `canvas_url` links the review page: `--page review`"].each { |text| assert_includes design_section, text }
    [create_section, change_section].each { |text| assert_includes text, 'as "Link a milestone to its design" says' }
    assert_equal ["https://claude.ai/artifact/…#artboard-…"] * 2, example.scan(/"design_url": "([^"]*)"/).flatten
    assert_includes example, "\"canvas_url\": \"https://claude.ai/artifact/…#page-…\""
    ["keeps the canvas link", "page it shares"].each { |text| refute_includes everything, text }
    ["?page=", "claude.ai/design/p/"].each { |text| refute_includes everything + canvas, text }
  end

  def test_project_md_names_its_own_folder_and_the_cadre_skill_for_any_skill_that_follows_it
    ["[design_link.rb](design_link.rb), in project.md's folder", "ruby <project.md's folder>/design_link.rb <canvas_url> --board <file>",
     "ruby <project.md's folder>/design_link.rb <canvas_url> --page review"].each { |text| assert_includes design_section, text }
    assert_includes create_section, "so whoever implements it uses the `cadre:cadre` skill:"
    refute_includes project, "this skill"
  end

  def test_older_canvases_keep_page_links
    ["When `pages` has no `review` page", "--page <id>", "the canvas link stays as it is"].each { |text| assert_includes design_section, text }
  end

  def test_changing_a_project_keeps_the_canvas_link_as_pulled
    ["Keep every `number`, the `slug`, the `version` and the canvas link exactly as pulled",
     "When the person asks to change the canvas link, tell them it clears its design approvals"].each { |text| assert_includes change_section, text }
  end

  def test_a_new_milestone_gets_its_rows_and_its_number_is_reported
    [%q{When the milestone has a screen, draw its designs as "Add a milestone to a canvas" in [canvas.md](canvas.md) says},
     %q{When the project has no canvas yet, follow "Draw a canvas for a project without one" instead: it sets every link},
     "`design_url`", "Report the new number", "its spec and designs come after the update",
     "pull the project again, set that entry's `design_url`"].each { |text| assert_includes change_section, text }
    ["Draw its page in the project's design canvas", "its spec and page come after", "Pull once more", "edit that one entry"].each { |text| refute_includes change_section, text }
  end

  def test_step_9_reports_a_project_without_a_design
    assert_includes create_section, "When the session had no Artifact tool, say the project has no design yet"
  end

  def test_a_project_without_a_canvas_gets_one_later
    later = section(project, "### Draw a canvas for a project without one")
    ["has no `canvas_url` and a milestone with a screen", "[canvas.md](canvas.md)", "`canvas_url`", "`design_url`",
     "confirm the canvas is shared with the team", "Once the person confirms it is shared",
     "cadre project update <file> --json"].each { |text| assert_includes later, text }
    assert_includes router_line("project.md"), "draw a project's canvas"
  end

  def test_its_example_milestones_are_usable_slices_not_layers
    refute_includes example, "The API stores a reminder date"
    assert_includes example, "Members get a reminder before a wish expires"
  end

  def test_nothing_is_registered_before_the_person_approves
    assert_operator create_section.index("Register nothing until the person approves"), :<, create_section.index("cadre project create <file> --json")
  end

  def test_the_feature_spec_says_it_is_tracked_in_cadre
    [FEATURE_LINE, "When a spec the person named lacks the line, add it and leave the commit to them."].each { |text| assert_includes create_section, text }
    assert_includes project_refusals, "change it on the spec's tracking line too"
  end

  def test_a_corrected_spec_is_committed_alone_or_left_to_the_person
    [%q{commit only the spec file, with the `git` commands "The handoff" in [the brainstorming skill](../brainstorming/SKILL.md) gives}, "leave the commit to them"].each { |text| assert_includes create_section, text }
    ["git commit", "never push"].each { |text| refute_includes create_section, text }
  end

  def test_it_reports_the_json_url_and_explains_zero_based_paths
    assert_includes create_section, "`url` field"
    assert_includes create_section, %q{On a `422`, fix it as "When `cadre` refuses" says.}
    refute_includes create_section, "then run the command again"
    ["0-based positions", "milestones.1.repos.0"].each { |text| assert_includes project_refusals, text }
    refute_includes everything, "Report the URL from"
  end

  def test_it_turns_the_spec_into_bare_repo_names
    ["bare", "not `acme/shop-api`", "A file path is not a repo name",
     "Take a repo name only from the spec or from the person, and ask when unsure", "the repo that must deploy first listed first"].each { |text| assert_includes repos_section, text }
  end

  def test_it_names_a_milestones_apps
    ["cadre repo show <repo> --json", '"repos": ["kinfield/kinfield", "kinfield/kinfield-family"]', "the API before the frontend",
     "A repo with one app stays a bare repo", "When the spec doesn't say which apps, ask the person",
     "A milestone lists a repo one way only: bare, or by its apps",
     "No repo <repo> on <server>.", "stays a bare `repo` unless the spec names its apps"].each do |text|
      assert_includes repos_section, text
    end
    assert_includes create_section, %q{its `repos` as "A milestone's `repos`" says}
    ["the API before the frontend", "isn't connected yet"].each { |text| assert_equal 1, repos_section.scan(text).size, text }
    assert_includes repos_section, "A repo with several apps, or a one-app repo with that app still to connect, gets one `repo/app` entry per app the milestone expects"
    refute_includes repos_section, "That repo, and"
    assert_includes change_section, %q{name their apps, as "A milestone's `repos`" says}
    assert_includes limits, "| `repos` | 1–10 per milestone, no repeats, each `repo` or `repo/app`"
  end

  def test_a_milestones_spec_says_it_is_tracked_in_cadre
    assert_includes write_section, MILESTONE_LINE
  end

  def test_a_milestones_spec_holds_only_its_part_of_the_feature_spec
    assert_includes write_section, "It holds only this milestone's part of the feature spec"
    ["Not shipped", "It has no"].each { |text| refute_includes write_section, text }
  end

  def test_it_pulls_a_spec_edits_it_and_pushes_it_with_its_base
    ["update the spec of", "cadre spec pull <project>/<n> -o <file> --json", "cadre spec push <project>/<n> <file> --json", "--base <version>",
     "has no spec yet.", "previous version", "pull again first"].each { |text| assert_includes update_section, text }
    ["changed since you pulled it. Pull it again.", "tell the person who (`updated_by`)", "No milestone <project>/<n> on <server>."].each do |text|
      assert_includes project_refusals, text
    end
  end

  def test_a_push_leaves_design_links_to_changing_a_project
    assert_includes update_section, %q{A push changes only the spec; a design link changes as "Change a project" says.}
    ["exactly as Cadre stores it", "exactly as written", "a design link is set when the project is created"].each { |text| refute_includes update_section, text }
  end

  def test_it_shows_a_spec_under_its_own_heading
    assert_includes section(project, "## Show a milestone's spec"), "`cadre spec pull <project>/<n>`"
    refute_includes update_section, "To show the person a spec"
  end

  def test_it_no_longer_asks_before_replacing_a_spec
    ["nothing shows it yet", "ask the person before pushing"].each { |text| refute_includes everything, text }
  end

  def test_it_changes_and_archives_a_project
    ["cadre project pull <slug> -o <file> --json", "cadre project update <file> --json", "cadre project archive <slug>",
     "cadre project unarchive <slug>", "its number is retired for good", "only once the person agrees"].each { |text| assert_includes change_section, text }
    ["<slug> changed since you pulled it", "is archived. Run cadre project unarchive", "No project <slug> on <server>.",
     "milestones.<i>.number: …"].each { |text| assert_includes project_refusals, text }
  end

  def test_changing_a_project_names_no_colette_skill
    refute_match(/colette:/, change_section)
  end

  def test_a_new_milestone_gets_its_spec_once_cadre_has_numbered_it
    assert_includes change_section, "cadre spec push <slug>/<n> <spec-file> --json"
    assert_includes change_section, "Pull the project again"
    assert_includes change_section, "no `number`, no `spec` and no `design_url`"
    assert_includes change_section, "leave `spec` out of its entry"
    refute_match(/with its spec written as/, change_section)
    assert_operator change_section.index("cadre project update <file> --json"), :<, change_section.index("cadre spec push <slug>/<n>")
    refute_includes change_section, "spec push <slug>/<n> <spec-file> --base"
  end

  def test_an_unarchived_project_keeps_its_file
    assert_includes change_section, "continue with the same file: unarchiving doesn't change the version"
  end

  def test_limits_name_the_spec_and_link_rules
    ["100 000", "not blank", "https://", "2 000"].each { |text| assert_includes limits, text }
  end

  # canvas.md

  def canvas = read("canvas.md")

  def test_canvas_md_belongs_to_project_md
    assert_includes skill, "`canvas.md` and `design_link.rb` belong to project.md"
    refute_includes skill, "brainstorm.md"
    ["# Draw a project's canvas", "## Before you start", "## Create the canvas", "## Styles from the code", "## The part pages",
     "## The review page", "## Check the canvas", "## Add a milestone to a canvas"].each { |heading| assert_match(/^#{Regexp.escape(heading)}$/, canvas) }
  end

  def test_the_canvas_is_one_per_project_from_the_design_type
    ["one canvas per project", "Design artifact type", "follow the instructions its create result carries"].each { |text| assert_includes canvas, text }
  end

  def test_the_canvas_builds_without_a_design_system
    styles = section(canvas, "## Styles from the code")
    ["the app's own code", "the files its styles were read from", "Ask before reading a repo other than the current one",
     "ask the person where its styles come from"].each { |text| assert_includes styles, text }
    create = section(canvas, "## Create the canvas")
    ["Build it without a design system", "whichever ones the Artifact tool lists"].each { |text| assert_includes create, text }
    refute_includes create, "When that result lists design systems"
  end

  def test_part_pages_hold_a_row_per_milestone_in_full_context
    parts = section(canvas, "## The part pages")
    ["one page per part", "the spec's sections", "one row per milestone", "labelled with the milestone's number and title",
     "a row on each page", "`M<n>-<part>-<screen>-<size>.dc.html`", "`<screen>` is", "left to right", "1440, 1024 and 390", "393 × 852",
     "the phone size alone", "`stores`", "header and navigation", "full height", "no board and no `design_url`", "its pull request"].each { |text| assert_includes parts, text }
    refute_includes canvas, "diagram"
    refute_includes canvas, "The project has a mobile app"
  end

  def test_the_review_page_shows_every_final_state
    review = section(canvas, "## The review page")
    ["page id `review`", "final state", "`review-<part>-<screen>-<size>.dc.html`", "at the same sizes", "Approve the design"].each { |text| assert_includes review, text }
  end

  def test_the_canvas_check_reads_its_criteria_from_canvas_json
    check = section(canvas, "## Check the canvas")
    ["`boards` in `project/canvas.json`", "every part it changes", "at the sizes its screen has", "every screen the project changes",
     "Open each board", "header and navigation"].each { |text| assert_includes check, text }
    refute_includes check, "1440, 1024 and 390"
  end

  def test_links_are_left_to_project_md
    assert_equal 1, canvas.scan(%q{as "Link a milestone to its design" in [project.md](project.md) says}).size
    ["--board", "--page", "#artboard-"].each { |text| refute_includes canvas, text }
    refute_includes design_section, "A milestone with no screen"
  end

  def test_an_older_canvas_gets_a_page_per_new_milestone
    add = section(canvas, "## Add a milestone to a canvas")
    ["When `pages` has a `review` page", "update the review page", "Then check the canvas again", "When `pages` has no `review` page",
     "its own page", "This step is done when"].each { |text| assert_includes add, text }
  end

  def test_without_the_artifact_tool_the_project_has_no_design_yet
    ["no Artifact tool", "without `canvas_url` and `design_url`", "skip the rest of this file"].each { |text| assert_includes section(canvas, "## Before you start"), text }
    refute_includes section(canvas, "## Before you start"), "register the project"
  end

  def test_no_skill_file_says_claude_design
    skill_files.each { |path| refute_includes File.read(path), "Claude Design", File.basename(path) }
  end

  # milestone.md

  def start_section = section(milestone, "## Start a milestone")
  def track_section = section(milestone, "## Track a milestone's implementation")
  def design_check = section(milestone, "## Check the design")
  def owner_check = section(milestone, "## Check the owner")
  def link_section = section(milestone, "## Link a pull request by hand")
  def first_step = section(milestone, "## The first step with no pull request")
  def milestone_refusals = section(milestone, "## When `cadre` refuses")

  def test_it_starts_a_milestone_with_one_plan_and_one_pull_request_per_repo
    ["cadre project pull", "cadre spec pull <slug>/<n>", "docs/superpowers/specs/<slug>-<n>.md",
     "in its own session",
     %q{as "Update a milestone's spec" in [project.md](project.md) says}].each do |text|
      assert_includes start_section, text
    end
    ["No project <slug> on <server>.", "No milestone <slug>/<n> on <server>."].each { |text| assert_includes milestone_refusals, text }
  end

  def test_it_commits_only_the_spec_copy
    ["git add <path>", 'git commit -m "docs: spec of <slug>/<n>" -- <path>', "cadre reads only its own"].each { |text| assert_includes start_section, text }
  end

  def test_it_works_in_a_hidden_worktree_inside_the_main_checkout
    ["`superpowers:using-git-worktrees`", "The person has agreed to a worktree: make one without asking.",
     "a hidden folder of the main checkout", "`.claude/worktrees/<branch>`", "`.worktrees/<branch>`",
     "`git worktree list`", "git worktree add .worktrees/<branch> <branch>",
     "`git switch -c <branch>`, or `git switch <branch>` when it already exists",
     "This step is done when `git branch --show-current` prints `<branch>` in a worktree under the main checkout and `cadre skills track` has run there.",
     "The main checkout stays on its branch"].each { |text| assert_includes start_section, text }
    assert_equal 1, start_section.scan("git switch -c").size
    assert_operator start_section.index("superpowers:using-git-worktrees"), :<, start_section.index("git add <path>")
    assert_operator start_section.index("`git worktree list`"), :<, start_section.index("`superpowers:using-git-worktrees`")
    ["a native tool makes only new branches", "move into it"].each { |text| assert_includes start_section, text }
    ["git branch --show-current` prints the repo's default branch", "the default branch stays as it was"].each { |text| refute_includes start_section, text }
  end

  def test_it_skips_the_commit_when_the_spec_copy_is_unchanged
    assert_includes start_section, "already holds this text, as when a milestone is started again, skip the commit."
    ["creating the folder", "there is nothing to commit"].each { |text| refute_includes start_section, text }
  end

  # With no folder linked, Claude Desktop opens the last one it was in, often the milestone's first repo.
  # A spec inside the prompt can quote the sentence, and the session can start another milestone later.
  # The claim takes ownership, so a session in the wrong checkout stops before it.
  def test_a_session_in_the_wrong_repo_stops_before_the_claim
    order = ["1. Pull the project into a temporary `.json` file:", "Then, in this order:",
             %q{   - Find which repo this checkout is, as "Which repo" in [code-host.md](code-host.md) says, and take the first case that fits:},
             %q{     - The launch prompt's first line starts this milestone, `<slug>/<n>`, its last line, whole, is `Work in the <repo> repo.`, and this checkout is another repo. Only that last line counts: a title or a spec can quote the sentence. Tell the person which repo this session is in and that the prompt starts the milestone in `<repo>`. Tell them to start a new session with the same prompt and pick their checkout of `<repo>` as its folder; there they run `cadre link` once, or ask you to, and Cadre's Start button opens in it from then on. Then stop.},
             %q{     - It is none of the milestone's repos: name the milestone's repos to the person in deploy order, name the step the milestone starts at, the first step with no pull request found as "The first step with no pull request" says, and stop. Each repo of the milestone is started the same way, in its own session in that repo.},
             "     - Otherwise carry on.",
             %q{   - Check the design, as "Check the design" says.},
             %q{   - Check the owner, as "Check the owner" says.},
             "   - Pull its spec into a temporary `.md` file: `cadre spec pull <slug>/<n> -o <tmp>.md --json`.",
             "\n2. This repo's part is the milestone's steps that name this repo. Decide what the pull request covers:"]
    assert_in_order order, start_section
    ["Which repo", "Check the design", "Check the owner"].each { |name| assert_equal 1, start_section.scan(%("#{name}")).size, name }
  end

  def test_step_two_ends_knowing_this_repos_part_and_its_app
    ["This step is done when you know this repo's part and, for one app's pull request, its app.",
     "the app the person named, otherwise the first of this repo's app steps with no pull request"].each { |text| assert_includes start_section, text }
    assert_operator start_section.index("for one app's pull request, its app"), :<, start_section.index("git switch -c <branch>")
  end

  def test_one_pull_request_covers_the_whole_repo_unless_the_work_splits_by_app
    ["When those steps name this repo's apps and the work splits by app, the pull request is for one app",
     "Otherwise one pull request covers every step of this repo, and its `Cadre:` line names no app"].each { |text| assert_includes start_section, text }
    refute_includes start_section, "When they name this repo's apps"
  end

  def test_it_starts_a_milestone_from_its_app_steps
    ["a repo/app entry is its repo", "the first step with no pull request",
     %q{found as "The first step with no pull request" says}, "`<slug>-<n>-<app>` for one app's pull request"].each { |text| assert_includes start_section, text }
    ["cadre status <slug> --json", "`number`", "`steps` in deploy order", "`app` (null for a whole-repo step)",
     "the open and merged `pull_requests` that count on it", "The first step whose `pull_requests` is empty",
     "Ask the person which step is next when every step already has a pull request, or when they say one isn't linked yet",
     "`cadre status` counts only linked pull requests",
     %q{and one from a fork, or opened before Cadre was connected to its code host, is linked as "Link a pull request by hand" says}].each { |text| assert_includes first_step, text }
    refute_includes first_step, "When it is unclear"
    ["gh pr list", "<slug>/20", "owner.login"].each { |text| refute_includes milestone, text }
  end

  def test_step_5_hands_over_to_cadre_writing_plans
    assert_includes start_section, "5. Plan this repo's part with the `cadre:writing-plans` skill: load it, and hand it the milestone `<slug>/<n>`, the spec copy's path, this repo's part and, for one app's pull request, its app."
    ["REQUIRED SKILL", "Execute the plan", "\n6. "].each { |text| refute_includes start_section, text }
    refute_includes milestone, "this skill"
  end

  def test_the_pull_request_description_follows_cadre_pr_description
    refute_includes milestone, "## The pull request's description"
    ["reads exactly `Cadre:", "- [ ]"].each { |text| refute_includes milestone, text }
    assert_includes router, "Before writing, checking or editing a pull request's title or description, load `cadre:pr-description`: it holds the `Cadre:` line and `## Before deploying` rules."
  end

  def test_the_pull_request_lists_what_a_deploy_needs_first
    refute_includes milestone, "ticks an item in GitHub"
    refute_includes track_section, "Load `cadre:pr-description`"
  end

  def test_it_tracks_the_implementation_of_a_spec_or_plan
    ["When its pull request is already open without its `Cadre:` line, add that line,",
     %q{When it is from a fork and has that line, but `cadre status <slug> --json` lists it under none of the milestone's steps, link it as "Link a pull request by hand" says.},
     "its increment `<i>` is milestone `<slug>/<i>`", "as \"Start a milestone\" says"].each { |text| assert_includes track_section, text }
  end

  # The skills a branch loads are recorded only once it is tracked. A failure costs the record, never the work.
  def test_starting_a_milestone_tracks_the_skills_of_its_branch
    assert_in_order ["3. Work on the milestone's branch", "`git switch -c <branch>`",
                     %q{On `<branch>`, in the worktree, run `cadre skills track <slug>/<n>`, as "Track the skills" says.},
                     "This step is done when `git branch --show-current` prints", "\n4. Copy the spec"], start_section
  end

  # A plan goes on in new sessions, some in a fresh container whose git config ties no branch to a milestone.
  def test_each_session_that_implements_starts_with_the_skills_of_its_branch
    assert_equal %q{- Before the first task you build in this session, on the milestone's branch, run `cadre skills track <slug>/<n>`, with the milestone the line under the title names, as "Track the skills" says.}, track_section[/^- .*$/]
  end

  def test_what_tracking_does_and_its_failure_are_said_once
    assert_equal "`cadre skills track <slug>/<n>` ties the branch it runs on to the milestone, so that the skills loaded there are recorded, on this computer. When it fails, whatever it prints, tell the person what it printed and go on.",
                 section(milestone, "## Track the skills").strip
    assert_equal 3, milestone.scan("`cadre skills track <slug>/<n>`").size
  end

  def test_tracking_an_implementation_leaves_the_owner_alone
    refute_includes track_section, "Check the owner"
  end

  def test_it_skips_the_owner_of_a_done_milestone_and_one_already_checked
    assert_includes owner_check, "Skip this check once it is done for this milestone in this session. Skip it too when the milestone is finished: the `next_step` of its entry in `milestones`, from `cadre status <slug> --json`, is null."
    assert_operator owner_check.index("Skip this check"), :<, owner_check.index("cadre project claim")
  end

  def test_it_claims_the_milestone_and_says_what_was_taken
    assert_includes owner_check, %q{Run `cadre project claim <slug> --milestone <n> --json`. When its `claimed` is `project`, tell the person "You own <name> now."; when it is `milestone`, "Milestone <n> of <name> is yours now." `<name>` is the project's name in the pulled file.}
  end

  def test_it_takes_the_first_case_that_fits_the_answer
    cases = ["Then take the first case that fits the answer.",
             "- `yours` is true, or `milestone_owner` is null: the check is done.",
             %q{- `under_way` is true: unless the person was warned, tell them "<email> owns milestone <n> and it's under way. You can work on it with them; it stays theirs. Say go on to carry on.", then stop until they do. The check is done.},
             %q{- Any other answer: unless the person was warned, tell them "<email> owns <the project | milestone <n>> since <date>. Starting milestone <n> means you'll both be working on it. Say go on to start anyway: milestone <n> becomes yours.", then stop until they do. Then run the claim again with `--anyway`, and tell them what it took, as above. When its `yours` is still false, tell them "Milestone <n> stays <email>'s." The check is done.}]
    cases.each { |text| assert_includes owner_check, text }
    assert_equal cases, cases.sort_by { |text| owner_check.index(text) }
  end

  def test_it_names_the_owner_and_since_when
    assert_includes owner_check, %q{`<email>` is `milestone_owner`'s `email`, and `<date>` its `since` as a day, such as Dec 24. `<the project | milestone <n>>` is "the project" when `project_owner` has the same `email` and `since`.}
  end

  # A title or a spec can quote the sentence, and the session can start another milestone of the same owner.
  def test_only_this_milestones_launch_prompt_says_the_person_was_warned
    assert_includes owner_check, "The person was **warned** when the launch prompt's first line starts this milestone, `<slug>/<n>`, and its third line, whole, is `I know <email> owns it; start it anyway.`, with `milestone_owner`'s `email`. Only that line counts: a title or a spec can quote it."
    assert_operator owner_check.index("**warned**"), :<, owner_check.index("Run `cadre project claim")
  end

  def test_it_checks_the_design_before_the_first_task
    assert_includes track_section, %q{- Before building the first task you build in this session, check the design of `<slug>`, the project the line under its title names, as "Check the design" says. The session running the plan checks, not a subagent handed one task.}
  end

  def test_a_pending_design_stops_until_the_person_says_to_go_on
    ["Otherwise, run `cadre status <slug> --json` and read its `design`.",
     "When its `state` is `pending`, nobody has validated the project's design yet:",
     "`approvals` of `required`", "its `canvas_url`", "its `project_url`, where they approve it",
     "Tell them you go on when they say so, then stop until they do.",
     "Once they do, carry on from where you stopped.",
     "When `state` is anything else, or there is no `design`, carry on."].each { |text| assert_includes design_check, text }
    refute_match(/fewer than|two approvals|\b2\b/, design_check)
  end

  def test_the_persons_word_on_the_design_covers_the_milestone_for_the_session
    ["Once the person has said to go on for this milestone in this session, skip this check,",
     %q{as when `cadre:writing-plans` runs steps of "Start a milestone" again after a split or a spec change, or when the plan it wrote is executed in the same session.},
     "A new session checks again."].each { |text| assert_includes design_check, text }
    assert_operator design_check.index("skip this check"), :<, design_check.index("Otherwise, run `cadre status <slug> --json`")
  end

  def test_it_links_a_pull_request_by_hand_and_relays_the_cli_errors
    ["A pull request from a fork, one opened without the `Cadre:` line, or one opened before Cadre was connected to its code host,", "`cadre pr link <pr-url> <slug>/<n> --json`", "`--none` in place of `<slug>/<n>` to unlink it", "`project_url`",
     "A `Cadre:` line in the description overrides this link, so edit that line; on a pull request from a fork, this link stays."].each { |text| assert_includes link_section, text }
    refute_includes link_section, "wins at its next sync"
    ["No milestone <slug>/<n> on <server>.", "`Cadre found no pull request at <url>.`: check the URL with the person.",
     %q{as "Change a project" in [project.md](project.md) adds it},
     "url: is in a repo no project names"].each { |text| assert_includes milestone_refusals, text }
  end

  def test_it_links_a_pull_request_to_an_app
    assert_includes link_section, "with `--app <app>` for one app"
    assert_includes milestone_refusals, "app: must be lowercase letters, digits, - or _"
    refute_includes milestone, "as `cadre repo show` lists it"
    ["Its app is one of the repo's connected apps, its `name` from `cadre repo show <repo> --json`'s `targets`",
     "gets it connected under the step's name before the PR names it: pass `--name <app>` with the step's app",
     "unless its Fly app has that name already, or it is a releases app, which takes the repo's name",
     "When the app is already connected under another name, rename it to the step's name, as \"Rename an app\" says, once the person confirms.",
     "When it can't be connected yet, tell the person and ask whether to wait, or to open the pull request with a `Cadre:` line that names no app",
     "When a step of this repo names an app not connected yet, tell the person the PR counts on every step of this repo and shows as deployed only once every app its steps name is connected."].each { |text| assert_includes start_section, text }
    refute_includes link_section, "refuses a name none"
    assert_includes milestone_refusals, "check with the person which of the apps it lists the pull request is for, or connect the app first, as [connect.md](connect.md) says."
    assert_includes link_section, "takes a connected app's name from `cadre repo show <repo> --json`"
    ["`app: <repo> has no app <app>. Its apps: …`", "`app: <repo> has no app connected yet: …`"].each { |text| assert_includes milestone_refusals, text }
    refute_includes milestone, "app: needs a milestone"
  end

  # code-host.md

  def which_repo = section(code_host, "## Which repo")
  def default_branch = section(code_host, "## The default branch")
  def changing = section(code_host, "## Changing a pull request")

  def test_the_router_names_code_host_md_as_a_file_the_others_send_to
    assert_includes router, "`code-host.md` holds which repo a checkout is, its default branch and how a pull request is changed: the other files say when to read it."
  end

  def test_which_repo_takes_the_first_case_that_fits
    cases = ["- The address ends with a repo's `full_name`, right after a `/` or a `:`: the checkout is that repo.",
             "- Only the address's last part matches, a repo's name or the last part of a repo's `full_name`, as after a move or on a fork: ask the person whether the checkout is that repo. On no, take the next case.",
             "- None: the checkout is another repo. Tell the person so, with the address: a repo renamed on its code host shows there."]
    assert_in_order cases, which_repo
    ["3. Take the first case that fits, whatever the case of the letters:",
     "With no origin, tell the person, and ask which repo the checkout is.",
     "2. Read the `full_name` of each repo in question, a milestone's repos or the one a prompt names: `cadre repo show <repo> --json`.",
     "With no repo to compare with, as when a project's `repos` are written, the name is the last part of the address, in lowercase."].each { |text| assert_includes which_repo, text }
  end

  def test_a_repo_cadre_does_not_know_never_stops_which_repo
    assert_includes which_repo, "On `No repo <repo> on <server>.`, Cadre doesn't know that repo yet and it has no `full_name`: go on with the others."
  end

  # The command the file gives prints no user name or token: it is run on each form of address.
  def test_reading_the_origin_cuts_the_user_name_the_token_and_git
    command = which_repo[/```bash\n(.*?)\n *```/m, 1]
    { "https://oauth2:made-up@gitlab.com/acme/web/api.git" => "https://gitlab.com/acme/web/api",
      "https://ana:p@ss@gitlab.com/acme/api.git" => "https://gitlab.com/acme/api",
      "https://github.com/acme/api/" => "https://github.com/acme/api",
      "https://made-up@github.com/acme/api" => "https://github.com/acme/api",
      "https://codeberg.org/acme/api.git" => "https://codeberg.org/acme/api",
      "ssh://git@git.acme.example:2222/acme/api.git" => "ssh://git.acme.example:2222/acme/api",
      "git@github-work:acme/api.git" => "git@github-work:acme/api" }.each do |origin, printed|
      Dir.mktmpdir do |dir|
        system("git", "init", "-q", dir, exception: true)
        system("git", "-C", dir, "remote", "add", "origin", origin, exception: true)
        output, = Open3.capture2e({ "GIT_CONFIG_GLOBAL" => File::NULL }, "sh", "-c", command, chdir: dir)
        assert_equal printed, output.strip
      end
    end
  end

  def test_the_default_branch_comes_from_git
    ["`git ls-remote --symref origin HEAD` prints it, `<default>`, on its `ref:` line, after `refs/heads/`.", "With no such line, ask the person."].each { |text| assert_includes default_branch, text }
  end

  # Under "Changing a pull request" and not "The default branch": a new worktree and a release start from the origin's.
  def test_a_forks_pull_request_merges_into_the_main_repos_default_branch
    assert_in_order ["When the origin refuses, tell the person what it printed, and stop.",
                     "On a fork, the pull request merges into the main repo's default branch: in the steps below, `<default>` is the one this command prints, run in the checkout, read as \"The default branch\" says.",
                     "It asks the origin's address with the fork's `<path>`, such as `ana/web/api`, replaced by the main repo's `<full_name>`, and cuts from what it prints any token that address holds:",
                     "```bash", "2. Take `<host>`"], changing
    refute_match(/fork/, default_branch)
  end

  def fork_command(path, full_name) = changing[/```bash\n(.*?)\n *```/m, 1].sub("<path>", path).sub("<full_name>", full_name)

  # A git that refuses prints the address it was given, as the real one does with a token that stands for the user name.
  REFUSING_GIT = <<~SH
    #!/bin/sh
    [ "$1" = remote ] && PATH="$REAL_PATH" exec git "$@"
    echo "$3" > "$ASKED"
    echo "fatal: could not read Password for '$3'" >&2
    exit 128
  SH

  def test_the_main_repo_is_asked_as_the_origin_is_and_no_token_is_printed
    { "https://made-up@github.com/ana/api.git" => ["https://made-up@github.com/acme/api.git", "https://github.com/acme/api.git"],
      "https://ana:p@ss@gitlab.com/ana/api" => ["https://ana:p@ss@gitlab.com/acme/api", "https://gitlab.com/acme/api"],
      "ssh://git@git.acme.example:2222/ana/api.git" => ["ssh://git@git.acme.example:2222/acme/api.git", "ssh://git.acme.example:2222/acme/api.git"],
      "git@github.com:ana/api.git" => ["git@github.com:acme/api.git"] * 2,
      "git@github-work:ana/api.git" => ["git@github-work:acme/api.git"] * 2 }.each do |origin, (asked, printed)|
      Dir.mktmpdir do |dir|
        system("git", "init", "-q", dir, exception: true)
        system("git", "-C", dir, "remote", "add", "origin", origin, exception: true)
        FileUtils.mkdir(File.join(dir, "bin"))
        File.write(File.join(dir, "bin", "git"), REFUSING_GIT, perm: 0o755)
        env = { "GIT_CONFIG_GLOBAL" => File::NULL, "REAL_PATH" => ENV["PATH"], "ASKED" => File.join(dir, "asked"),
                "PATH" => "#{File.join(dir, "bin")}:#{ENV["PATH"]}" }
        output, = Open3.capture2e(env, "sh", "-c", fork_command("ana/api", "acme/api"), chdir: dir)
        assert_equal asked, File.read(File.join(dir, "asked")).strip
        assert_equal "fatal: could not read Password for '#{printed}'", output.strip
      end
    end
  end

  def test_the_command_reads_the_main_repos_default_branch_not_the_forks
    Dir.mktmpdir do |dir|
      { "ana/web/api" => "master", "acme/web/api" => "main" }.each do |path, branch|
        system("git", "init", "-q", "--bare", "-b", branch, File.join(dir, "#{path}.git"), exception: true)
        tree = IO.popen(["git", "-C", File.join(dir, "#{path}.git"), "mktree"], "r+") { |io| io.close_write; io.read.strip }
        commit, = Open3.capture2({ "GIT_AUTHOR_NAME" => "Ana", "GIT_AUTHOR_EMAIL" => "ana@example.com", "GIT_COMMITTER_NAME" => "Ana", "GIT_COMMITTER_EMAIL" => "ana@example.com" },
                                 "git", "-C", File.join(dir, "#{path}.git"), "commit-tree", "-m", "first", tree)
        system("git", "-C", File.join(dir, "#{path}.git"), "update-ref", "refs/heads/#{branch}", commit.strip, exception: true)
      end
      checkout = File.join(dir, "checkout")
      system("git", "clone", "-q", File.join(dir, "ana/web/api.git"), checkout, exception: true)
      output, = Open3.capture2e("sh", "-c", fork_command("ana/web/api", "acme/web/api"), chdir: checkout)
      assert_match(%r{^ref: refs/heads/main\tHEAD$}, output)
    end
  end

  def test_a_pull_request_is_opened_from_a_pushed_branch
    assert_includes changing, "1. To open one, push its branch to the origin when the origin lacks its last commit. When the origin refuses, tell the person what it printed, and stop."
  end

  def assert_in_order(texts, whole)
    positions = texts.map { |text| whole.index(text) || flunk(text) }
    assert_equal positions.sort, positions
  end

  def test_the_host_is_read_off_an_address_printed_without_its_token
    assert_includes changing, %q{2. Take `<host>`, the host name without user or port, from the pull request's address or, before there is one, from the origin's, printed as step 1 of "Which repo" prints it.}
  end

  def test_gh_is_checked_first_then_glab_then_the_host_an_ssh_alias_stands_for
    assert_in_order ["3. Run these checks in order until one succeeds; a missing tool fails its check too:",
                     "- `gh auth status --active --hostname <host>`. On `unknown flag: --active`, run it without `--active`;",
                     "- `glab auth status --hostname <glab-host>`, `<glab-host>` being `<host>`, or `<host>:<port>` when the address starts with `http` and holds a port.",
                     "When both fail and `<host>` was taken from an ssh origin's address, it can be an alias such as `github-work`: `<host>` becomes the `hostname` that `ssh -G <host>` prints, or `github.com` when that is `ssh.github.com`, or `gitlab.com` when that is `altssh.gitlab.com`. When this changes `<host>`, run the checks once more.",
                     "4. Use the tool whose check succeeds."], changing
  end

  def test_gh_changes_a_pull_request_where_it_is_signed_in
    ["to open, on the pull request's branch: `gh pr create --base <default> --title <title> --body-file <file>`",
     "in a checkout on no branch, as a release's worktree, add `--head <branch>`", "on a fork, add `--repo <full_name>`",
     "to edit: write `gh pr view <pr-url> --json body -q .body` to a temporary file, make only that change there, then run `gh pr edit <pr-url> --body-file <file>`"].each { |text| assert_includes changing, text }
  end

  # glab takes a repo named without its host for gitlab.com's, and refuses to open from a checkout whose origin it doesn't know.
  def test_glab_opens_by_the_full_address_from_outside_the_checkout
    ["With `glab`, which takes a repo named without its host for one on gitlab.com, so `--repo` always holds the full address:",
     "to open, from a new temporary folder, since `glab` fails in a checkout whose origin's host it doesn't know: `glab mr create --yes --repo https://<glab-host>/<path> --source-branch <branch> --target-branch <default> --title <title> --description-file <file>`",
     "`<path>` is the repo's whole path in the origin's address, such as `acme/web/api`, and `<file>` a full path",
     "On a fork, `--repo` takes `https://<glab-host>/<full_name>`, and add `--head <path>`;"].each { |text| assert_includes changing, text }
  end

  def test_glab_edits_by_the_pull_requests_address_and_its_repos
    assert_includes changing, "to edit: write `glab mr view <pr-url> --repo <repo-url> --output json --jq .description` to a temporary file, make only that change there, then run `glab mr update <pr-url> --repo <repo-url> --description-file <file>`. `<repo-url>` is the part of `<pr-url>` before `/-/`."
  end

  # A failed glab mr view prints its error as JSON on stdout: written back, it would replace the description.
  def test_nothing_is_written_after_a_command_that_failed
    assert_includes changing, "Run each of its commands on its own. When one fails, the read of an edit included, go straight to step 5."
  end

  # An update replaces the whole description: written from an old read, it undoes what someone else changed since.
  def test_an_edit_is_made_on_the_description_read_right_before_the_update
    assert_includes changing, "To edit, with the change made, read the description once more right before the update: when it differs from the first read, make the change on the second read instead."
  end

  def test_each_tool_keeps_its_commands_under_step_4
    assert_in_order ["4. Use the tool whose check succeeds.", "When one fails,", "To edit, with the change made,",
                     "With `gh`:", "`gh pr create --base", "`gh pr view <pr-url>",
                     "With `glab`, which takes", "`glab mr create --yes", "`glab mr view <pr-url>",
                     "5. Otherwise the person makes the change."], changing
  end

  def test_without_a_signed_in_tool_the_person_changes_the_pull_request
    ["Then give them all it takes, word for word, and stop until they say it is done:",
     "to open: the branch, the `<default>` it merges into, the title and the whole description. Ask for the new pull request's address;",
     "to edit: the pull request's address and the exact change, the line to add or the item to tick, named as the person or `cadre deploy` named it."].each { |text| assert_includes changing, text }
  end

  # Cadre ignores a fork's line: without this step, the pull request stays on no milestone.
  def test_a_pull_request_from_a_fork_is_linked_once_its_line_is_there
    assert_in_order ["4. Use the tool whose check succeeds.", "5. Otherwise the person makes the change.", "and stop until they say it is done:",
                     %q{6. When the change opened a pull request from a fork with a `Cadre:` line, or added or changed that line on one, by you or by the person, link it to the milestone and the app the line now names, as "Link a pull request by hand" in [milestone.md](milestone.md) says: Cadre follows the line only on a pull request from a branch of the repo itself.}], changing
  end

  def test_the_person_hears_why_the_change_is_theirs
    assert_in_order ["5. Otherwise the person makes the change. Tell them why it is theirs, by the first of these that fits:",
                     "- a command failed in step 4: the error it printed;",
                     "- `<host>` is `github.com`: `gh` is missing or not signed in, and once it is installed, `gh auth login` lets you do it next time;",
                     "- `<host>` is `gitlab.com`, or the pull request's address holds `/-/merge_requests/`: `glab` is missing or not signed in, and once it is installed, `glab auth login --hostname <glab-host>` lets you do it next time;",
                     "- any other host: you have no tool signed in to `<host>`.",
                     "and stop until they say it is done:"], changing
  end

  def test_only_code_host_md_names_glab_and_no_file_names_fj
    skill_files.each do |path|
      text = File.read(path)
      refute_match(/\bfj\b/, text, path)
      refute_match(/\bglab\b/, text, path) unless path.end_with?("cadre/code-host.md")
    end
  end

  def test_each_file_that_needs_the_code_host_links_its_section
    { start_section => ["Which repo", "The default branch"], track_section => ["Changing a pull request"],
      repos_section => ["Which repo"], tick_section => ["Changing a pull request"],
      release_build => ["Which repo", "The default branch", "Changing a pull request"] }.each do |text, names|
      names.each { |name| assert_includes text, %("#{name}" in [code-host.md](code-host.md) says) }
    end
  end

  def test_only_code_host_md_and_the_pictures_name_gh
    skill_files.reject { |path| path.end_with?("cadre/code-host.md") }.each do |path|
      text = File.read(path)
      text = text.sub(section(text, "## Pictures"), "") if path.end_with?("pr-description/SKILL.md")
      refute_match(/\bgh\b/, text, path)
    end
  end

  def test_the_old_github_only_wordings_are_gone
    skill_files.each { |path| refute_match(/ticked in GitHub|GitHub App|defaultBranchRef|gh repo view/, File.read(path), path) }
  end

  # skills.md

  SKILLS_HEADINGS = ["# A repo's Skills table", "## Read the table", "## Check each row", "## Load what the work needs",
                     "## No Skills table", "## Draft a Skills table", "## The table's shape"].freeze

  def skills = read("skills.md")
  def read_table = section(skills, "## Read the table")
  def check_rows = section(skills, "## Check each row")
  def load_skills = section(skills, "## Load what the work needs")
  def no_table = section(skills, "## No Skills table")
  def draft_table = section(skills, "## Draft a Skills table")
  def table_shape = section(skills, "## The table's shape")

  def test_skills_md_has_its_sections
    assert_equal SKILLS_HEADINGS, skills.scan(/^#+ .*$/)
  end

  def test_it_reads_the_table_with_the_script
    assert_includes read_table, %q{ruby <skills.md's folder>/skills_table.rb "$(git rev-parse --show-toplevel)"}
    ["<repo root>", "It prints JSON"].each { |text| refute_includes read_table, text }
  end

  def test_it_stops_on_a_missing_plugin_and_names_its_install_command
    ["among the skills this session can load", "its Install command", "a new session",
     "what the script names", "no row lists", "`@AGENTS.md`", "Check every row before answering",
     "name every such row to the person in one answer, and stop"].each { |text| assert_includes check_rows, text }
    refute_includes check_rows, "Then stop"
    assert_equal 1, check_rows.scan(/\bstop\b/).size
  end

  def test_each_plan_task_names_the_skills_it_needs
    assert_equal "Load every row whose When fits the work, before planning.", load_skills.strip
    assert_includes skills, "Read it whenever you plan, as the `cadre:writing-plans` skill says"
    refute_includes skills, "this skill"
  end

  def test_no_table_offers_to_draft_and_never_blocks
    ["draft it now or go on without it", "Going on without it is always allowed"].each { |text| assert_includes no_table, text }
  end

  def test_drafting_proposes_every_fitting_skill_and_waits_for_the_person
    ["manifests", "user and project settings", "every skill the session can load for that kind of work", "a frontend app gets every frontend skill",
     "neither a plugin nor installable from a public source", "writes nothing until the person confirms", "npx skills add",
     "ln -s ../../.agents/skills/<name> .claude/skills/<name>", ".claude/settings.json", "extraKnownMarketplaces", "@AGENTS.md"].each do |text|
      assert_includes draft_table, text
    end
  end

  def test_the_table_shape_is_exact
    ["| Skill | When | Install |", "committed in .agents/skills/", "claude plugin install <plugin>@<marketplace>",
     "When names the work in plain words (`Ash resources or domains`), not a file glob (`lib/**/*.ex`)."].each { |text| assert_includes table_shape, text }
  end

  def test_skills_md_names_no_skill_of_its_own
    refute_match(/colette|elixir-phoenix|flutter|frontend-design:|vercel:|superpowers:/, skills)
  end

  def test_it_routes_the_skills_table_request
    assert_includes description, "write a repo's Skills table"
    assert_operator description.split.size, :<=, 100
    assert_match(/^- \[skills\.md\]\(skills\.md\): read and check a repo's Skills table when `cadre:writing-plans` plans; .*"Write this repo's Skills table"/, router)
  end

  def test_each_section_says_where_to_go_next
    ["exits non-zero", "show the person its output and stop", %q{go on to "Check each row"}].each { |text| assert_includes read_table, text }
    assert_includes check_rows, %q{go on to "Load what the work needs"}
    assert_includes no_table, %q{go on to "Load what the work needs"}
    [%q{go on to "Check each row"}, "while planning a milestone, on the milestone's branch", "otherwise on the branch the person names, asking which when they name none", "commit only those files", "while planning"].each { |text| assert_includes draft_table, text }
    refute_includes draft_table, "while starting a milestone"
    refute_includes draft_table, "on their own"
  end

  def test_drafting_ends_once_no_row_has_problems
    assert_includes draft_table, "until the script reports no `problems`, then name any `unlisted` folders"
    refute_includes draft_table, "no `problems` and no `unlisted`"
    assert_includes draft_table, "after the table"
  end

  # connect.md

  def fly_app = section(connect, "## A Fly app")
  def fly_org = section(connect, "### Connect a Fly org")
  def vercel_app = section(connect, "## A Vercel app")
  def vercel_team = section(connect, "### Connect a Vercel team")
  def mobile_app = section(connect, "## A mobile app")
  def store_key = section(connect, "### Connect a store's key")
  def set_again = section(connect, "## Set an app again")
  def status_urls = section(connect, "## Status URLs")
  def tokens_and_keys = section(connect, "## Tokens and keys")
  def target_fields = section(connect, "## A target's fields")
  def connect_refusals = section(connect, "## When `cadre` refuses")

  def test_a_run_connects_one_platform_under_its_own_heading
    ["## A Fly app", "## A Vercel app", "## A mobile app", "## Releases on the code host", "## An app that reports its own deploys", "## Any other host"].each_cons(2) do |first, second|
      assert_operator connect.index(first), :<, connect.index(second)
    end
    assert_includes connect, %q{follow the one section for where it runs: "A Fly app", "A Vercel app", "A mobile app", "Releases on the code host", "An app that reports its own deploys" or "Any other host"}
    refute_match(/^(6|7|8|9|10|11)\. /, connect)
    assert_includes connect, "Then, by what was asked:\n\n- To connect an app,"
    refute_match(/^\d\. To /, connect)
    assert_includes connect, "To connect or disconnect a Fly org, a Vercel team or a store's key, follow the section of that name under its platform."
    refute_match(/\bstep \d/, connect)
  end

  def test_it_shows_sets_and_unsets_a_repos_targets
    ["cadre repo show <repo> --json", "cadre repo set <repo> --fly-app <app> --json", "cadre repo set <repo> --platform <name> --json", "not tracked",
     "cadre repo unset <repo> --platform <name> --json", "When the app's deploy can't make that call, `cadre repo set <repo> --platform <name> --json` records its host"].each { |text| assert_includes connect, text }
    ["reads as its field names say", "`name` is unique across the repo's platforms", "`status_url` sits next to `settings`, not inside it",
     '`live` is `"live"`, `"not_live"`, `"not_checked"`, or `null` with nothing to check',
     "`stores` is empty for any app but a mobile one", "That is expected"].each { |text| assert_includes target_fields, text }
    ["`platform`;", "`not_live_since`", "`last_deploy`", "`tracked`: whether", "not a sign"].each { |text| refute_includes target_fields, text }
    assert_includes connect, %q{or "where does it release?" from these fields, and for a mobile app "which build is public?" from `stores`}
    refute_includes connect, "`null` for Fly"
  end

  def releases = section(connect, "## Releases on the code host")
  def reporting = section(connect, "## An app that reports its own deploys")

  def test_it_connects_an_app_that_reports_its_own_deploys
    ["on the team's own hardware, or on a host cadre can't read", "how it deploys to production, a pipeline or a script someone runs",
     "`cadre repo set <repo> --platform webhook --name <app> --json`, with `--status-url <url>` when it has one"].each { |text| assert_includes reporting, text }
    ["blocks nothing, until its first report", "later steps of a milestone wait for it"].each { |text| assert_includes reporting, text }
  end

  # Only `cadre repo token` prints the call, under the token, so the agent builds it.
  def test_it_adds_the_call_as_the_last_step_of_the_production_deploy
    call = <<~'CALL'.gsub(/^(?=.)/, "   ")
      ```bash
      curl --fail-with-body --retry 3 --max-time 30 \
        '<url>/api/repositories/<repo>/apps/<app>/deploys' \
        -H "Authorization: Bearer $CADRE_DEPLOY_TOKEN" \
        -d commit="$(git rev-parse HEAD)"
      ```
    CALL
    assert_includes reporting, call
    ["the last step of the production deploy, after any check that the app runs", "`<url>` is the one `cadre whoami --json` prints",
     "`CADRE_DEPLOY_TOKEN` comes from the pipeline's secrets", "the commit deployed",
     "In a script someone runs, the call comes last, and the token from that machine's environment or a git-ignored file, never a tracked one.",
     "`--fail-with-body` needs curl 7.76 or later: check a self-hosted runner's.",
     "one deploy of the repo runs at a time (`concurrency` in GitHub Actions)", "can read as a rollback"].each { |text| assert_includes reporting, text }
  end

  # The call's secret has one name in the CLI's text, so two apps of a repo would share it, and one would answer 403.
  def test_each_reporting_app_of_a_repo_has_its_own_secret
    assert_includes reporting, "When the repo has another app that reports its own deploys, name this app's secret apart, such as `CADRE_DEPLOY_TOKEN_WEB`, and tell the person that name: `cadre repo token` prints `CADRE_DEPLOY_TOKEN`."
  end

  # A command run with `!`, or in the app's own terminal panel, prints where Claude reads.
  def test_the_person_makes_the_deploy_token
    assert_includes reporting, "Ask the person to run `cadre repo token <repo> --name <app>` in a terminal outside this session, where it prints the token once, and to save it as the secret the call reads, before the call merges"
    assert_includes tokens_and_keys, "A deploy token goes the other way: `cadre repo token` prints it, so the person runs it in a terminal outside this session, not with `!` or in the app's Terminal panel, and saves it where the call reads it. One seen in chat has leaked: they run `cadre repo token` again to replace it, and save the new one."
    assert_includes reporting, "The call it prints is already in place: only the token is theirs to add."
  end

  def test_an_app_that_moves_off_an_untracked_host_leaves_one_app
    assert_includes reporting, "When the repo has a target named after that host, such as `render`, remove it with `cadre repo unset <repo> --platform render --json`, once the person confirms"
  end

  def test_it_says_what_each_answer_to_the_call_means
    ["the app is deployed all the same, and running the failed job again repairs it", "- `401`:", "- `403` `wrong_app`:", "- `422` at `commit`:", "- `429` or `503`:",
     "whoever made it left the organization", "push the commit first",
     "the token isn't for the app the address names: check `<repo>` and `<app>` against `cadre repo show`, then that the secret holds this app's token"].each { |text| assert_includes reporting, text }
  end

  # Any token it had goes with the app, so a call left behind fails from then on. A `401` names no reason.
  def test_a_reporting_app_removed_takes_its_call_with_it
    assert_includes section(connect, "## Remove an app"), "So does a reporting app's token: take its call out of its deploy too, or every deploy from then on ends in a `401`."
    assert_includes reporting, "- `401`: look for the app in `cadre repo show <repo> --json`. When it is gone, take the call out."
  end

  def test_the_shared_sections_cover_an_app_that_reports_its_own_deploys
    assert_includes status_urls, "- **An app that reports its own deploys.** It has no default: without a status URL it isn't monitored, and its PRs stop at Deployed."
    assert_includes set_again, "- **An app that reports its own deploys:** `--name`, and `--status-url` when it has one. Its token stays as it is."
    assert_includes target_fields, "A webhook app's own `account` is `null` too, and its `tracked` is `false` until its first report."
    assert_includes refusal(connect_refusals, "app: <app> is on <host>, which takes no token: set it with --platform webhook`"),
                    %q{as "An app that reports its own deploys" says}
  end

  def test_it_connects_a_repo_that_ships_as_releases
    ["ships as releases on its code host", "cadre repo set <repo> --platform releases --json",
     %q{The app takes the repo's name; when a milestone step names it otherwise, rename it as "Rename an app" says.},
     "Report the target the JSON body holds", "the newest published release that isn't a pre-release",
     "reads Deployed once a release holds it", "the later steps of its milestone wait for that release",
     "a PR already merged but in no release makes those later steps read Blocked until the next release",
     "such as a CLI whose CI publishes a binary for each tag", "cadre reads releases on GitHub, GitLab and Forgejo.",
     "On GitLab, which has no pre-release flag, the tag decides", "`v1.2.0-rc.1`", "`v1.2.3-hotfix`"].each { |text| assert_includes releases, text }
    ["--status-url", "--name", "cadre deploy"].each { |text| refute_includes releases, text }
  end

  def test_it_names_the_releases_refusal
    assert_equal "- `platform: cadre can't read releases on <host> yet`: tell the person, and stop.",
                 refusal(connect_refusals, "platform: cadre can't read releases on <host> yet")
    ["must be empty: a repo's releases", "no server to check"].each { |text| refute_includes connect_refusals, text }
  end

  def test_it_asks_whether_an_app_is_a_further_one_or_a_move
    ["a further app or a move", "--name <existing>", "read `cadre repo show <repo> --json` again", "--fly-config <file>",
     "Report the target the JSON body holds"].each { |text| assert_includes fly_app, text }
    refute_includes everything, "To move an app instead"
    ["umbrella", "Cadre finds the connected", "takes the Fly app's name", "a monorepo has several"].each { |text| refute_includes connect, text }
  end

  def test_it_connects_a_fly_org_once_the_person_agrees_and_pipes_its_token
    ["Ask the person first", "fly tokens create readonly -o <org> -n cadre | cadre fly org add <org>", %q{as "Tokens and keys" says},
     "cadre fly org remove <org>", "in their own terminal", "No token given. Pipe it in, or type it when asked."].each { |text| assert_includes fly_org, text }
    assert_operator fly_org.index("Ask the person first"), :<, fly_org.index("| cadre fly org add <org>")
    ["<token>", "--token"].each { |text| refute_includes connect, text }
  end

  def test_it_connects_vercel_apps_and_teams
    ["--vercel-project", "--name <app>", "--vercel-dir", "`cadre deploy <repo>` deploys it, as [deploy.md](deploy.md) says",
     %q{3. Read the answer's `status_url` as "Status URLs" says for Vercel.}].each { |text| assert_includes vercel_app, text }
    assert_equal 1, connect.scan("status_url_note").size
    ["cadre vercel team add", "cadre vercel team remove", "Account Settings, then Tokens", "a token scoped to the team",
     "`vercel tokens add` can only make a token for the whole account", "in their own terminal", "team-scoped", "dashboard",
     %q{as "Tokens and keys" says}].each { |text| assert_includes vercel_team, text }
  end

  def test_connecting_a_mobile_app_hands_its_tags_to_release_md
    assert_includes mobile_app, %q{4. Once the app is connected, tell the person that cadre reads the git tag of each build, then tag each store's public build as "Tag a build cadre shows untagged" in [release.md](release.md) says.}
    ["### Tag each build", "`prod-v<version>-<build>`", "`git tag <tag>"].each { |text| refute_includes connect, text }
  end

  # release.md

  def build_tag = section(release, "## A build's tag")
  def release_build = section(release, "## Release a build")
  def untagged = section(release, "## Tag a build cadre shows untagged")

  def test_release_md_says_cadre_releases_nothing_and_reads_tags
    ["Cadre releases nothing", "the repo's own pipeline", "only the tag tells cadre"].each { |text| assert_includes release[/\A.*?(?=^## )/m], text }
  end

  def test_a_build_s_tag_is_named_once
    ["`prod-v<version>-<build>`", "`stg-v<version>-<build>`", "`prod-v1.8.15-6188`", "`version: <version>+<build>`", "`pubspec.yaml`",
     "the commit the build is made from"].each { |text| assert_includes build_tag, text }
    assert_equal 1, skill_files.sum { |path| File.read(path).scan("prod-v<version>-<build>").size }
  end

  def test_it_releases_a_build_it_bumps_and_tags_once_the_person_confirms
    ["Cadre's Release menu starts here", "\"a production build\" or \"a staging build\"", "ask the person which",
     %q{Its `Cadre organization: <slug>.` line sets the session's organization, as "Before you start" in [SKILL.md](SKILL.md) says.},
     "when the checkout is another repo", "ask the person where that repo's checkout is, and work there",
     "Remove the release worktree when the release starts again from step 1 or stops.", "A question to the person pauses the release, and the release worktree stays for their answer.",
     "`git fetch origin`", "`git show origin/<default>:pubspec.yaml`",
     "`git ls-remote --tags --refs origin 'prod-v*' 'stg-v*'`", "its last `-<build>`", "`cadre repo show <repo> --json`",
     "one above the highest", "above every store's public version (a store whose `public_build` or `public_build.version` is `null` has none)",
     "the highest public version with its patch plus one", "a store takes no new build of a version it has released",
     "Ask the person to confirm", "it may start CI there", "Push nothing before they say yes", "When they decline, stop.",
     "fill the part they left from step 3, and take `<version>+<build>` when it is `<digits>.<digits>.<digits>+<digits>`, its build is above the highest in step 2, and its version is above every store's public version; otherwise say which it fails and ask again",
     "Run `mktemp -d`, then `git worktree add --detach <tmp>/release origin/<default>`", "run the git commands of this step and step 6 with `git -C <tmp>/release`", "the person's branch and uncommitted work stay as they are",
     "commit only that file", "`chore: bump version to <version>+<build>`", "`git push origin HEAD:<default>`", "never with `--force`",
     "not a fast-forward", "branch protection", "tell the person, and on their yes run `git push origin HEAD:refs/heads/release-<version>-<build>`",
     "open a pull request from it into `<default>`, titled as the commit,", "Then ask the person to say when it is merged",
     %q{`git log origin/<default> --format=%H -G'^version: <version>\+<build>$' -- pubspec.yaml | tail -n 1`}, "When it prints nothing, tell the person and stop.", "a squash merge changes its SHA",
     "Any other refusal: tell the person what it printed, and stop.",
     "by its full SHA", "`git tag <tag> <commit> && git push origin <tag>`", "Never move or delete a tag.",
     "Start the build from the tag, as the repo's root `AGENTS.md` says.",
     "A build this machine makes runs in the release worktree, checked out at the tag first: `git -C <tmp>/release checkout --detach <tag>`.",
     "A build CI makes starts from the tag alone.", "leave the build to the person, naming the tag",
     "Once a build this machine makes has finished, CI's has started, or the build is left to the person, remove the release worktree.", "within 15 minutes", "Staging",
     "When a store refuses the build, for its number or its version, the tag stays and its number is spent: tell the person what the store said"].each { |text| assert_includes release_build, text }
    assert_equal 2, release_build.scan("start again from step 1").size
    assert_equal 2, release_build.scan("starts again from step 1").size
    assert_equal 2, release_build.scan("Any other refusal: tell the person what it printed, and stop.").size
    assert_operator release_build.index("Ask the person to confirm"), :<, release_build.index("`git worktree add")
    assert_operator release_build.index("`git tag <tag>"), :<, release_build.index("Start the build from the tag")
    assert_operator release_build.index("Start the build from the tag"), :<, release_build.index("remove the release worktree.")
    refute_includes release, "cadre deploy"
  end

  def test_it_tags_a_public_build_and_a_build_out_for_tests
    ["`cadre repo show <repo> --json`", "When `public_build` is `null`, the store has no public build yet: there is nothing to tag.",
     "`public_build.tag`", "A public build is a production build", "(its `version` and `build_number`)",
     "When `version` is `null` (Google Play gives none)",
     "out for tests, in review, or approved and not released", "lists only public builds", "Ask the person whether it is staging or production",
     "`git log --all -G'^version: .*\\+<build>$' --format='%h %s' -- pubspec.yaml`", "the commit that bumped past that build",
     "Ask the person to confirm the commit, since cadre has no commit for an untagged build.",
     %q{as "A build's tag" says}, "for them to run in a checkout of that repo: `git tag <tag> <commit> && git push origin <tag>`",
     "The person runs it, never you."].each { |text| assert_includes untagged, text }
    assert_operator untagged.index("Ask the person to confirm the commit"), :<, untagged.index(%q{as "A build's tag" says})
  end

  def test_it_connects_a_mobile_app
    ["--app-store-app <id>", "--play-package <name>", "Apple ID", "one store or both", "Apps page", "Report the stores"].each { |text| assert_includes mobile_app, text }
    assert_includes set_again, "setting the app again replaces its stores. Pass both each time for an app on both stores, and the one it has for an app on one. A store left out is taken off."
    assert_includes status_urls, "A mobile app and a repo's releases have no server and take no status URL: cadre refuses `--status-url` for them."
    assert_equal 1, connect.scan("refuses `--status-url`").size
    assert_includes connect_refusals, "- `App Store: no connected key reads <id> (asked: <key-id>)`"
  end

  def test_a_store_key_is_added_by_the_person
    ["cadre app-store key add <key-id> --issuer <issuer-id>", "cadre google-play account add", "their own terminal", "Setup page",
     %q{as "Tokens and keys" says}, "cadre app-store key remove <key-id>", "cadre google-play account remove <email>"].each { |text| assert_includes store_key, text }
  end

  def refusal(text, prefix) = text[/^- `#{Regexp.escape(prefix)}.*$/] || flunk("no refusal #{prefix}")

  def test_a_missing_refusal_line_fails
    error = assert_raises(Minitest::Assertion) { refusal("- `Something else.`", "No such refusal.") }
    assert_equal "no refusal No such refusal.", error.message
  end

  def test_it_reads_a_mobile_app_s_stores_field_by_field
    ["a store's `public_build` is `null` until cadre saw one", "A mobile app's own `account` is `null` and its `tracked` is `false`",
     "cadre reads the build's tag, so it knows the build's commit once the tag is pushed",
     "until a build public on every store has its tag", "its card lists the PRs each build holds",
     "until then its merged PRs stay Merged"].each { |text| assert_includes target_fields, text }
    refute_includes connect, "later release"
    ["has a `label`", "its `build_number` and `since`"].each { |text| refute_includes target_fields, text }
    assert_includes connect, %q{Answer "where does it deploy?" or "where does it release?" from these fields, and for a mobile app "which build is public?" from `stores`}
    assert_includes target_fields, "A releases app's own `account` is `null` too: cadre reads its releases through the organization's code host connection."
  end

  def test_it_asks_for_the_ids_a_mobile_app_needs
    ["the number in its App Store Connect address (`6443635924`)", "the Google Play package name (`com.example.app`)",
     "with `--name <app>` when the repo has more than one app"].each { |text| assert_includes mobile_app, text }
  end

  def test_it_says_once_when_cadre_shows_a_store_s_public_build
    ["each with the key or account that reads it",
     "cadre shows each store's public build on its Apps page within 15 minutes"].each { |text| assert_includes mobile_app, text }
    refute_includes connect, "Cadre asks each store which build is public"
    assert_equal 1, connect.scan("15 minutes").size
  end

  def test_a_store_key_file_is_asked_for_in_the_persons_terminal_and_never_read
    ["which asks for the key's `.p8` file", "which asks for the service account's JSON key file",
     "Once they say it is added, set the app that was waiting for it"].each { |text| assert_includes store_key, text }
    assert_includes tokens_and_keys, TOKEN_GUARDRAIL
  end

  def test_it_explains_the_no_connected_key_error
    ["no connected key or account reads that app", "The parentheses say what cadre asked", "Check the Apple ID or the package name with the person",
     %q{as "Connect a store's key" says}].each { |text| assert_includes refusal(connect_refusals, "App Store: no connected key reads"), text }
  end

  def test_it_explains_the_https_only_refusal
    line = refusal(connect_refusals, "Cadre sends a key or a token over https only. Sign in to an https address first.`")
    ["isn't https, and nothing was sent", "Tell the person: only they choose Cadre's address, and they sign in to an https one in their own terminal;",
     "then the person runs their add again in their own terminal, or you run the Fly pipe again."].each { |text| assert_includes line, text }
    refute_includes line, "the add runs again"
    refute_match(/(tell|show) the person what (it|fly|vercel) printed|relay/i, connect)
  end

  def test_a_new_app_store_key_means_setting_its_apps_again
    ["set again each app the old key read", "The old key stays connected until then.", "a new JSON key"].each { |text| assert_includes store_key, text }
    ["<key-id> still reads <repos>.", "then remove this one.", "Do that in that order with the person"].each { |text| assert_includes connect_refusals, text }
  end

  def test_a_token_or_key_never_passes_through_claude_code
    ["without passing through Claude Code", "in their own terminal", "for a Fly org only, the pipe",
     "Ask the person only for names and IDs.", TOKEN_GUARDRAIL].each { |text| assert_includes tokens_and_keys, text }
    refute_includes connect, "print it, echo it"
    refute_includes connect, "These two ways are the only ones"
  end

  def test_it_renames_an_app
    assert_includes connect, %q{- To rename an app, follow "Rename an app".}
    rename = section(connect, "## Rename an app")
    ["cadre repo rename <repo> <app> <new-name> --json", "once the person confirms", "still find", "`former_names`",
     "`<app>` may be its name, a former name, or its Fly app or Vercel project", "It renames nothing on Fly or Vercel"].each { |text| assert_includes rename, text }
    assert_includes connect_refusals, "a set with `--name`, or a rename, to a name another app of the repo already answers to. Pick another name with the person."
    assert_includes connect_refusals, "Drop one, as \"Change a project\" in [project.md](project.md) does, once the person agrees, then rename."
    assert_includes connect_refusals, "an app on a host cadre can't read keeps its platform's name."
    assert_includes connect_refusals, "read the repo's apps and check the name with the person."
    assert_includes section(connect, "## A Fly app"), "and with `--name <app>` when a milestone step names the app other than its Fly app"
    ["a new Vercel app needs `--name <app>`", "`name: <name> is already an app of <repo>: pick another name.`", "`name: <name> was <other>'s name: pick another name.`",
     "`name: <name> is the <Platform> app of <other>: pick another name.`",
     "`name: <slug>/<n> would name <name> twice: drop one of its steps first.`",
     "`name: <app> is named after its platform and can't be renamed.`",
     "`<repo> has no app <app>. Run cadre repo show <repo>.`"].each { |text| assert_includes connect_refusals, text }
  end

  def test_it_removes_an_app_by_name
    assert_includes section(connect, "## Remove an app"), "cadre repo unset <repo> --name <app> --json"
    assert_includes section(connect, "## Remove an app"), "once the person confirms"
    refute_includes connect, "--platform vercel --name <app>"
  end

  def test_it_asks_for_a_status_url_when_it_connects_a_repo
    ["--status-url", "https", "2xx", "isn't monitored", "every 2 minutes", "health checks", "Deployed", "mobile",
     "production domain", "--no-status-url", "status_url_note", "without redirecting", "login page"].each { |text| assert_includes status_urls, text }
    [fly_app, vercel_app].each { |text| assert_includes text, %q{as "Status URLs" says} }
    refute_includes everything, "Don't ask for a status URL"
    refute_includes everything, "takes none yet"
    ["Pass it as `--status-url <url>`", "When `cadre` refuses the URL"].each { |text| refute_includes status_urls, text }
  end

  def test_setting_an_app_again_is_said_once_and_carries_every_setting_over
    ["Setting an app again (the same name) replaces its settings", "Read what is there before setting it", "Carry them over",
     "**Fly:** every flag `cadre help repo set` says a set replaces.",
     "A status URL left out is replaced by the production domain when it answers, and removed otherwise",
     "A Vercel target whose `status_url` is `null` keeps none only with `--no-status-url`, so ask the person whether it should stay unmonitored or take the default"].each do |text|
      assert_includes set_again, text
    end
    assert_equal 1, everything.scan(/replaces its settings/).size
    refute_includes connect, "`--fly-app`, `--fly-config` and `--status-url` each time"
    refute_match(/setting a platform again/i, everything)
  end

  def test_it_relays_the_deploy_target_errors
    ["Fly isn't connected on <server> yet. Add an org with cadre fly org add <org>.",
     "settings.app: isn't an app of a connected Fly org (", "Fly refused this token for <org>.",
     "Fly has no org <org> that this token can read.", "<org> still reads <repos>. Unset or move those targets first.",
     "No repo <repo> on <server>.",
     %q{as "Change a project" in [project.md](project.md) does}].each { |text| assert_includes connect_refusals, text }
  end

  def test_it_explains_the_vercel_error_lines
    ["Vercel isn't connected on <server> yet. Add a team with cadre vercel team add <team>.",
     "settings.project: isn't a project of a connected Vercel team (…)",
     "Vercel refused this token for <team>.", "Vercel has no team <team> that this token can read.",
     "<team> still reads <repos>. Unset or move those targets first."].each { |text| assert_includes connect_refusals, text }
  end

  def test_it_relays_the_refusals_of_an_app_by_name
    assert_includes connect_refusals, "<app> is already the <Platform> app of <other>, an app of <repo>. Set <other> instead, or unset it first."
    ["<name> is already a <Platform> app of <repo>. Unset it first.", "<repo> has <n> <Platform> apps: <apps>. Pass --name <app>.",
     "No Fly org <org> on <server>.", "No Vercel team <team> on <server>.", "there is nothing to remove"].each { |text| refute_includes connect, text }
  end

  def test_a_name_on_a_host_cadre_cant_read_is_set_again_without_it
    assert_includes refusal(connect_refusals, "name: isn't used on this platform`"),
                    "a host cadre can't read takes no `--name`. Set it with `--platform <name>` alone."
  end

  def test_it_relays_the_name_format_refusals
    ["`name: is required`", "`name: must be lowercase letters, digits, - or _`"].each { |text| assert_includes connect_refusals, text }
  end

  # deploy.md

  def deploy_steps = section(deploy, "# Deploy a repo")[/\A.*?(?=^## )/m]
  def deploy_anyway = section(deploy, "## Deploy anyway?")
  def tick_section = section(deploy, "## Tick a Before deploying item")
  def deploy_stops = section(deploy, "## When a deploy stops")
  def status_section = section(deploy, "## What can deploy, and what's next")

  def test_it_answers_what_can_deploy_and_what_is_next_from_cadre_status
    ["cadre status --json", "cadre status <slug> --json", "`can_deploy`", "`held`", "`blocked_by`", "`nothing_to_ship`", "`not_tracked`",
     "`next_step.text`", "in cadre's words", "answer from cadre alone: a status question deploys nothing"].each { |text| assert_includes status_section, text }
    ["rephrase", "Don't guess", "don't deploy"].each { |text| refute_includes status_section, text }
  end

  def test_it_looks_a_project_up_by_name_before_asking_for_its_status
    ["takes its slug", "`slug` of the entry of `cadre status --json`'s `projects` whose `name` matches",
     "ask which when none or several do", "use what the person typed as the slug when it is one"].each { |text| assert_includes status_section, text }
    refute_includes status_section, "cadre status <project>"
    assert_operator status_section.index("`slug` of the entry"), :<, status_section.index("cadre status <slug> --json")
  end

  def test_it_says_a_project_without_a_next_step_is_finished_or_archived
    assert_includes status_section, "When `next_step` is null, say the project is finished or archived, as `group` says."
  end

  def test_it_lists_each_project_s_next_step_when_no_project_is_named
    assert_includes status_section, "\"What's next?\" with no project named: run `cadre status --json` and give each project's `name` with its `next_step.text`"
  end

  def test_it_deploys_with_cadre_deploy_once_the_person_confirms
    ["cadre deploy <repo>", "Confirm first: a deploy can't be taken back.", "Once the person confirms", "600000", "run_in_background",
     "last_deploy", "commit unknown", "lists them as `targets`, each with a `name` and a `platform`",
     "It is done when the target's `last_deploy.commit` is the commit deployed.",
     "check once more a minute later. When it still doesn't, tell the person Cadre shows it once it wakes, and stop."].each { |text| assert_includes deploy_steps, text }
    assert_operator deploy_steps.index("Confirm first"), :<, deploy_steps.index("run the command in a checkout")
    ["fly deploy", "vercel deploy", "git status --porcelain", "without the confirmation"].each { |text| refute_includes deploy, text }
  end

  def test_cadre_deploy_is_the_one_way_to_deploy
    assert_includes deploy_steps, "`cadre deploy` is the one way to deploy here, whatever stops it. Never run a `fly` or `vercel` command to deploy."
  end

  def test_it_asks_which_app_to_deploy
    ["cadre repo show <repo> --json", "--app <name>", "--all", "only when the person asks for every app",
     "the deploy order puts first"].each { |text| assert_includes deploy_steps, text }
    ["<repo> has <n> apps: <apps>. Pass --app <name> or --all.", "<repo> has <n> apps: <apps>. Pass --app <name>, in deploy order.",
     "<repo> has apps on more than one platform. Deploy each with --app <name>, in deploy order.",
     "each once the person confirms"].each { |text| assert_includes deploy_stops, text }
    refute_includes deploy, "cadre deploy can't deploy it yet"
  end

  def test_it_says_a_releases_app_is_published_by_its_own_ci
    ci = "- `<repo>'s releases are published by its own CI.`: the app is a releases app, and nothing is deployed. Tell the person."
    no_app = "- `<repo> has no app cadre can deploy. …`: when its app is a releases app or reports its own deploys, follow its line above. Otherwise the repo has no app on Fly or Vercel that cadre tracks: connect one as [connect.md](connect.md) says."
    assert_equal ci, refusal(deploy_stops, "<repo>'s releases are published by its own CI.")
    assert_equal no_app, refusal(deploy_stops, "<repo> has no app cadre can deploy.")
    assert_operator deploy_stops.index(ci), :<, deploy_stops.index(no_app)
  end

  def test_it_says_a_webhook_app_deploys_itself
    assert_equal "- `<repo>'s own deploy releases it, then tells Cadre.`: the app reports its own deploys, and nothing is deployed. Tell the person to run its pipeline.",
                 refusal(deploy_stops, "<repo>'s own deploy releases it, then tells Cadre.")
  end

  def test_it_says_a_mobile_app_releases_through_the_stores
    assert_includes refusal(deploy_stops, "<repo>'s releases go through the stores."), "the app is a mobile app, and nothing is deployed"
    assert_includes deploy_stops, "Apps page"
    assert_includes refusal(deploy_stops, "<repo>'s releases go through the stores."), "To release a build, follow [release.md](release.md)."
    refute_includes deploy_steps, "mobile"
  end

  def test_it_deploys_vercel_repos_too
    ["runs on Fly or Vercel", "has no .vercelignore", "lacks what"].each { |text| assert_includes deploy, text }
  end

  def test_deploy_md_leaves_relaying_cadres_own_lines_to_skill_md
    assert_includes deploy_steps, %q{It stopped on a check or failed: follow "When a deploy stops" for the line it printed.}
    refute_match(/(tell|show) the person what (it|fly|vercel) printed|relay/i, deploy)
    ["isn't installed", "isn't signed in", "Any other failure is fly's own", "doesn't know the project", "has no app <app>. Its apps",
     "'s build failed:", "built but didn't go live", "cadre stopped while promoting"].each { |text| refute_includes deploy, text }
  end

  def test_the_vercel_deploy_keeps_its_safety_rules
    refute_includes deploy_stops, "tell the person the folder has no `.vercelignore`"
    ["you write no file named `.vercelignore`, anywhere", "You may propose its contents in chat only",
     "the person pushes it, or says to"].each { |text| assert_includes deploy_stops, text }
    ["Deploy anyway?", "exits 1 and builds nothing", "only once they confirm after seeing them all"].each { |text| assert_includes deploy_anyway, text }
    refute_includes deploy, "on Vercel as on Fly"
  end

  def test_it_passes_yes_only_after_the_person_confirms_the_open_items
    ["Not deployed.", "cadre deploy <repo> --yes", "only once they confirm", %q{tick it as "Tick a Before deploying item" says}].each do |text|
      assert_includes deploy_anyway, text
    end
    assert_operator deploy_anyway.index("Not deployed."), :<, deploy_anyway.index("--yes")
  end

  def test_it_confirms_a_blocked_deploy_before_passing_yes
    ["`#<n> is Blocked: <app> should run #<m> first.`", "`#<n> is Blocked: <app> should deploy first.`",
     "the release queue shows Blocked", "With `--app`, it lists only that app's items and Blocked PRs.",
     "say which PR is Blocked and what should go first, and propose deploying that first",
     "Run `cadre deploy <repo> --yes` only once they confirm after seeing them all, with the same `--app` or `--all`."].each do |text|
      assert_includes deploy_anyway, text
    end
    assert_operator deploy_anyway.index("is Blocked:"), :<, deploy_anyway.index("--yes")
  end

  def test_under_all_a_blocked_pr_the_run_clears_is_said_to_be_cleared
    assert_includes deploy_anyway,
                    "Under `--all`, when what should go first is an app the same run deploys first, say so: the run already deploys it first."
  end

  def test_it_checks_the_fly_config_name_before_setting_it
    ["isn't in this checkout", "Neither fly.production.toml nor fly.toml is in this checkout.", "--fly-config <file>",
     "Check the file's name with the person before setting it"].each { |text| assert_includes deploy_stops, text }
  end

  def test_setting_an_app_from_a_deploy_carries_its_settings_over
    pointer = %q{A fix below that runs `cadre repo set` sets the app again: read "Set an app again" in [connect.md](connect.md) first and carry every setting over.}
    assert_equal 1, deploy.scan(%q{"Set an app again"}).size
    assert_includes deploy_stops, pointer
    rerun = "Once a fix is made, deploy again when the person confirms: `cadre deploy <repo>` with the flags the fix leaves, the same `--app` or `--all` unless the fix chose another app. On Vercel, it builds and promotes again the apps that run deploys: the one `--app` names, or every app with `--all`."
    assert_includes deploy_stops, rerun
    refute_includes deploy, "builds and promotes every app again"
    assert_equal 1, deploy_stops.scan(/deploy again/i).size - deploy_stops.scan("then deploy again.`").size
  end

  def test_it_relays_a_deploy_of_an_app_with_no_fly_app
    ["<name> has no Fly app. Connect it with cadre repo set <repo> --fly-app <app> --name <name>.",
     "<repo> has no Fly app. Connect it with cadre repo set <repo> --fly-app <app>.",
     "<repo> has no app cadre can deploy."].each { |text| assert_includes deploy_stops, text }
  end

  def open_deploy_section = section(deploy, "## Open Deploy in the right folder")

  def test_it_explains_where_the_deploy_button_opens_and_links_only_when_asked
    ["`cadre link`", "opens Claude Desktop in the folder the person linked", "the folder it used last", "the prompt's last line names the repo",
     "Run it only when the person asks"].each { |text| assert_includes open_deploy_section, text }
    ["even from a linked worktree or a subfolder", "running it again replaces it"].each { |text| refute_includes deploy, text }
    refute_includes deploy, "## What a deploy does"
    assert_operator deploy.index("## Open Deploy in the right folder"), :<, deploy.index("## When a deploy stops")
  end

  def test_it_relays_cadre_links_own_answers
    no_table = refusal(open_deploy_section, "No Skills table in <path>/AGENTS.md. Setup shows how to write one: <url>/setup?part=skills`")
    ["the link is made", %q{offer to draft one, as "No Skills table" in [skills.md](skills.md) says}].each { |text| assert_includes no_table, text }
    ["Linked <repo> to <path>.", "A project names a repo before cadre knows it."].each { |text| refute_includes deploy, text }
    assert_includes refusal(open_deploy_section, "This folder isn't a checkout with an origin. Run cadre link in one.`"),
                    "ask the person where their checkout of the repo is, and run it there"
    refute_includes deploy, "cadre doesn't know <owner/name>. …"
  end

  def test_it_links_only_when_the_person_asks
    assert_includes open_deploy_section, "Run it only when the person asks."
    refute_match(/offer to (run|link)/, open_deploy_section)
  end

  def test_a_deploy_outside_the_repos_checkout_asks_for_a_new_session_there
    wrong_folder = section(deploy, "## When a deploy stops")[/^Wrong folder:\n\n(.*?)(?=\n\n\S)/m, 1] or flunk("no Wrong folder: lead-in")
    line = refusal(wrong_folder, "This folder isn't a checkout of <owner/repo>. Run cadre deploy in one.")
    ["the session runs outside that repo's checkout", "start a new session and pick their checkout of it as its folder",
     "there they run `cadre link` once, or ask you to", "the Deploy button opens in it from then on"].each { |text| assert_includes line, text }
  end

  def test_the_router_sends_cadre_link_to_deploy_md
    assert_includes router.lines.find { |line| line.include?("[deploy.md]") },
                    "remember where a repo's checkout is for cadre's Deploy button (`cadre link`)"
  end

  def test_it_ticks_a_before_deploying_item_only_once_told_it_is_done
    ["change only that item's `- [ ]` to `- [x]`",
     "reads Held", "When the person says an item is done, or you have just done it at their request:", "Items are ticked in the pull request's description, where Cadre reads them.",
     "its address is the `url` beside that `number`:\n\n- merged: `cadre status --json` lists it in `can_deploy`, under the `ships` of the app to deploy;\n- still open: `cadre status <slug> --json` lists it in its milestone, under the `pull_requests` of its repo's step. When you don't know its project, try each `slug` in `cadre status --json`'s `projects`.\n",
     "A merged pull request can be edited like any other.",
     "When the person's words match more than one item, ask which."].each { |text| assert_includes tick_section, text }
    refute_includes deploy, "Tick only what"
  end

  # Every skill file.

  def test_no_skill_file_names_colette
    skill_files.each { |path| refute_match(/colette/i, File.read(path), path) }
  end

  def test_skill_files_call_only_superpowers_cadre_and_engineering_review_on_a_condition
    # cadre:brainstorming and cadre:writing-plans are cadre's own skills, which "Create a project" and
    # "Start a milestone" call (EP-I3). cadre never depends on engineering-review unconditionally: each line
    # naming it is a planning rule holding the condition that brings it in, a Skills table that lists
    # engineering-review:break-check or a repo with a page under docs/.
    calls = skill_files.flat_map { |path| File.read(path).scan(/`([a-z][a-z0-9-]*:[a-z][a-z0-9-]*)`/).flatten }
    assert_equal %w[cadre:brainstorming cadre:cadre cadre:pr-description cadre:writing-plans engineering-review:break-check engineering-review:docs-pages superpowers:brainstorming superpowers:using-git-worktrees superpowers:writing-plans], calls.uniq.sort
    writing_plans = File.join(PLUGIN, "skills", "writing-plans", "SKILL.md")
    skill_files.each do |path|
      File.read(path).each_line.grep(/engineering-review/).each do |line|
        assert_equal writing_plans, path, line
        assert(line.include?("lists `engineering-review:break-check`") || line.include?("a page under `docs/`"), line)
      end
    end
    skill_files.each { |path| refute_match(/\bEP-[A-Z]\d/, File.read(path), path) }
  end

  def test_no_skill_file_pushes_or_commits_everything
    # An agent pushes only what the person confirmed (EP-I3): in "Release a build", the version bump, its branch when the
    # default branch is protected, and the tag; the tag push of an untagged build is the person's own; a pull request's
    # branch before it is opened, which code-host.md says in words. A PR's pictures need no push: `gh` uploads them.
    allowed = {
      "cadre/release.md" => ["`git push origin HEAD:<default>`", "`git push origin HEAD:refs/heads/release-<version>-<build>`",
                             "`git tag <tag> <commit> && git push origin <tag>`"]
    }
    skill_files.each do |path|
      text = File.read(path)
      allowed.each { |suffix, pushes| pushes.each { |push| text = text.gsub(push, "") } if path.end_with?(suffix) }
      refute_match(/git (push|commit -a|add (\.|-A))/, text, path)
    end
  end

  def test_release_md_names_each_push_in_its_own_section_once
    tag_push = "`git tag <tag> <commit> && git push origin <tag>`"
    assert_equal 1, release_build.scan(tag_push).size
    assert_equal 1, untagged.scan(tag_push).size
    assert_equal 2, release.scan(tag_push).size
    ["`git push origin HEAD:<default>`", "`git push origin HEAD:refs/heads/release-<version>-<build>`"].each do |push|
      assert_equal 1, release.scan(push).size, push
      assert_equal 1, release_build.scan(push).size, push
    end
  end
end

# The hooks run on every skill load of every session, tracked by Cadre or not, whatever the cadre on the machine.
class HooksTest < Minitest::Test
  COMMAND = "command -v cadre >/dev/null 2>&1 && cadre skills record --agent claude >/dev/null 2>&1; exit 0"
  EVENT = JSON.generate("hook_event_name" => "PostToolUse", "tool_name" => "Skill", "tool_input" => { "skill" => "cadre:cadre" })

  def hooks = JSON.parse(File.read(File.join(PLUGIN, "hooks", "hooks.json"))).fetch("hooks")

  def test_there_are_two_hooks_for_a_loaded_skill_and_a_typed_one
    hook = { "type" => "command", "command" => COMMAND, "timeout" => 5 }
    assert_equal({ "PostToolUse" => [{ "matcher" => "Skill", "hooks" => [hook] }],
                   "UserPromptExpansion" => [{ "hooks" => [hook] }] }, hooks)
  end

  # Runs each hook's command as Claude Code does, with only a fake cadre, or none, ahead of the system's own tools.
  def assert_silent_success(fake = nil)
    commands = hooks.values.flatten.flat_map { |group| group["hooks"] }.map { |hook| hook["command"] }
    refute_empty commands
    commands.each do |command|
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "cadre"), "#!/bin/sh\n#{fake}\n", perm: 0o755) if fake
        output, errors, status = Open3.capture3({ "PATH" => "#{dir}:/usr/bin:/bin", "SEEN" => dir }, "/bin/sh", "-c", command, stdin_data: EVENT)
        assert_equal ["", "", 0], [output, errors, status.exitstatus], command
        yield dir if block_given?
      end
    end
  end

  def test_without_cadre_a_hook_does_nothing
    assert_silent_success
  end

  # An older cadre exits 2 on a command it doesn't know, which Claude Code can take as "block this".
  def test_a_cadre_that_refuses_blocks_nothing
    assert_silent_success "echo 'unknown command' >&2\nexit 2"
  end

  def test_what_cadre_prints_stays_out_of_the_session
    assert_silent_success "echo out\necho err >&2"
  end

  def test_cadre_gets_the_hooks_json
    assert_silent_success(%(echo "$@" > "$SEEN/arguments"\ncat > "$SEEN/stdin")) do |dir|
      assert_equal "skills record --agent claude\n", File.read(File.join(dir, "arguments"))
      assert_equal EVENT, File.read(File.join(dir, "stdin"))
    end
  end
end

class PrDescriptionTest < Minitest::Test
  SKILL_PATH = File.join(PLUGIN, "skills", "pr-description", "SKILL.md")

  def skill = File.read(SKILL_PATH)
  def frontmatter = skill[/\A---\n(.*?)\n---\n/m, 1]
  include Sections

  def parts = section(skill, "## The parts")
  def part(number) = parts[/^#{number}\. (.*?)(?=^\d\. |^The check judges|\z)/m, 1] || flunk("no part #{number}")

  def test_frontmatter_names_the_skill_and_when_to_use_it
    assert_equal %w[description name], frontmatter.scan(/^([a-z-]+):/).flatten.sort
    assert_includes frontmatter, "name: pr-description"
    assert_includes frontmatter, "description: The standard for a pull request's title and description. Use when writing, checking or rewriting a PR title or description."
  end

  def test_it_says_what_the_standard_is_for_without_naming_other_plugins
    opening = skill[/^# PR description\n\n(.*?)\n\n## /m, 1]
    assert_includes opening, "whoever writes a PR follows it, and a review reads every PR against it for what is outdated or missing"
    ["engineering-principles", "review-companion"].each { |text| refute_includes opening, text }
  end

  def test_its_sections_and_parts_come_in_order
    headings = ["## The title", "## The parts", "## Template", "## Not essential", "## Marked spots", "## Pictures", "## Rewriting a description", "## A repository's own template"]
    outside_fences = skill.gsub(/^````markdown\n.*?^````\n/m, "")
    assert_equal headings, outside_fences.scan(/^## .*$/)
    names = ["What it does.", "Before deploying,", "How it works,", "Behind the scenes.", "Screenshots and videos,", "Break checks,", "The Cadre line,"]
    assert_equal names.each_with_index.map { |name, i| "#{i + 1}. **#{name}**" }, parts.scan(/^\d\. \*\*[^*]+\*\*/)
  end

  def test_the_title_gives_the_feature_and_its_place_in_a_sequence
    title = section(skill, "## The title")
    ["in a sequence: `<feature> (<i>/<n>): <what it delivers>`", "otherwise: `<feature>: <what it delivers>`",
     "the change edits a spec's `### Increment` status line;", "the description links a spec that has an `## Increments` section;",
     "the description says it is one step of a sequence", "the title already claims a place.",
     "A title whose number disagrees with the spec gives the wrong place."].each { |text| assert_includes title, text }
  end

  def test_the_title_example_is_a_feature_and_its_place
    assert_includes section(skill, "## The title"), "for example `Wish reminders (2/3): members choose when they are reminded`"
  end

  def test_behind_the_scenes_states_its_rules_in_words
    behind = part(4)
    ["the frontends and apps that depend on the change, whether each must change to keep working, and the order they deploy in — or that none must change.", "This line is always there",
     "A contract other apps use changes by adding the new first, moving every consumer, and removing the old only once no deployed consumer uses it, installed mobile app versions included",
     "The item also shows the change meets three conditions: it works while the previous version still runs during the rollout, with every column the previous version reads or writes still in place; what is unfinished is out of users' reach; and a rollback loses no data.",
     "the reason for each check the change turns off or weakens: a disabled lint, a new ignore, skip or baseline entry, a skipped test, a loosened threshold, or a pre-commit or CI step removed or made non-blocking."].each { |text| assert_includes behind, text }
    refute_includes skill, "elixir #"
    refute_includes skill, "never loosened"
  end

  def test_the_cadre_line_links_a_pull_request_and_names_its_app
    cadre_line = part(7)
    ["a line of its own that reads exactly `Cadre: <slug>/<n>`", "or `Cadre: <slug>/<n> <app>` for a pull request for one app",
     "Cadre reads this line and links the pull request to that milestone", "a PR without it shows as not linked",
     "The app is a connected app of the repo, by its name in Cadre: lowercase letters, digits, `-` or `_`.",
     "An app has to be connected before a PR names it", "its name from `cadre repo show <repo> --json`", "never from the repo's name", "Cadre also places a PR by an app's former name or its Fly app or Vercel project",
     "a name Cadre can't place links the PR to the milestone with no app",
     "A spec that names only its project `<slug>` maps its increment to a milestone as \"Track a milestone's implementation\" in the `cadre:cadre` skill says.",
     "A PR that Cadre does not track has no such line."].each { |text| assert_includes cadre_line, text }
    ["Follow the `cadre:cadre` skill", "milestone `<slug>/<i>`"].each { |text| refute_includes cadre_line, text }
  end

  def test_a_pull_request_from_a_fork_keeps_the_line_and_is_linked_once_open
    assert_includes part(7), %q{and a PR without it shows as not linked. A PR from a fork keeps the line, which Cadre ignores there: once it is open, link it as step 6 of "Changing a pull request" in [code-host.md](../cadre/code-host.md) says.}
  end

  def test_what_it_does_opens_on_a_story
    what = part(1)
    ["2–3 sentences", "60 words", "a member, an admin, the mobile app, a caller of the API", "real-looking values",
     "A change with no behaviour change (a rename, formatting, a dependency bump, docs only) is one line, with no story and no How it works."].each { |text| assert_includes what, text }
    assert_includes what, "who is a real role (a member, an admin, the mobile app, a caller of the API) or a named person."
    assert_includes what, "> A member wants to know when a milestone ships. Until now, they refreshed the project page. Now, they ring the milestone's bell and get an email when it deploys."
    assert_includes what, "The story reads `<Who> wants <goal>. Until now, <how they did it, or that they could not>. Now, <what they do and get, with real-looking values>.`"
  end

  def test_each_part_is_captions_within_its_limit
    assert_includes parts, "A caption is one fact on one line"
    assert_includes parts, "A part holds the story, captions, a diagram or a table, and nothing longer."
    ["3. **How it works,** for every change that adds or changes behaviour. When the path crosses more than one function or module, or has branches or actors a reader must follow, the diagram first,",
     "at most 5 captions of at most 20 words, each a fact the diagram cannot show.",
     "   - The path counts every function it calls, the change's own and the ones it reuses: a changeset, `Repo.update`, an event.",
     "A path that stays inside one function is one or two captions of at most 20 words, with no diagram."].each { |text| assert_includes "3. #{part(3)}", text }
    ["One bullet for each item that applies, at most 25 words", "sub-bullets of at most 25 words each"].each { |text| assert_includes part(4), text }
    assert_includes part(5), "one caption line: which screen and state it shows, and what changed on it."
    assert_includes skill[/^## Template\n(.*?)^## Not essential\n/m, 1], "\n- <a caption: one fact the diagram cannot show>\n"
    assert_includes section(skill, "## Not essential"), "The writer's cuts: detail a reader does not need to understand what changed and how it works."
  end

  def test_before_deploying_holds_what_a_deploy_needs_first_and_how_items_are_ticked
    before = part(2)
    ["A heading line that reads exactly `## Before deploying`, then one `- [ ]` item for each", "env var or secret", "another repo to deploy first", "a manual step",
     "Cadre reads this section by name and shows the pull request as held until its items are ticked", "A change that needs nothing has no section.",
     %q{Its items are ticked as "Tick a Before deploying item" in the `cadre:cadre` skill says.}].each { |text| assert_includes before, text }
  end

  def test_before_deploying_items_are_done_before_the_deploy_and_leave_milestone_order_to_cadre
    before = part(2)
    ["Each item is done, and ticked, before this pull request deploys.", "another repo's pull request reads `<repo>#<n> is deployed`",
     "The order of the steps of one Cadre milestone needs no item: Cadre shows the later step Blocked until the earlier one deploys.",
     "Getting this pull request into the default branch, such as retargeting it or merging the pull request under it, is part of merging it, not an item."].each { |text| assert_includes before, text }
    assert_includes skill, "- [ ] <an env var or secret to set or unset, `<repo>#<n> is deployed`, or a manual step>"
    assert_includes parts, "`## Before deploying` is the exception: its heading is exact."
    assert_includes section(skill, "## A repository's own template"), "It still holds `## Before deploying` as its own section, under that heading, and the Cadre line on a line of its own."
  end

  def test_a_draft_is_done_only_when_every_part_is_there_and_nothing_is_invented
    assert_includes parts, %q{A draft is done when each part is there in its shape or left out by its own "only when", every caption is within its part's limit, and every fact the writer does not know is a marked spot.}
    marked = section(skill, "## Marked spots")
    ["`> **Picture to add:** <screen> — <state>, <before | after>`", "`> **Video to add:** <flow>`",
     "`> **Break checks to add:** <runner> --table`", "a draft holds a marker on a line of its own, outside the captions, in exactly one of these forms",
     "- `> **Fact to add:** <what is missing>`, for a fact the writer does not know.",
     "A fact the writer does not know is asked for or left as a `Fact to add` marked spot. It is never invented.",
     "A marker is a step while the pictures, the table or the facts are being made or gathered, not a finished description: it is replaced by what it names before the PR is opened for review."].each { |text| assert_includes marked, text }
  end

  def test_pictures_are_captured_hosted_and_embedded
    pictures = section(skill, "## Pictures")
    assert_equal ["1. **Capture**", "2. **Host**", "3. **Embed**"], pictures.scan(/^\d\. \*\*\w+\*\*/)
  end

  def test_gh_uploads_the_pictures
    pictures = section(skill, "## Pictures")
    ["2. **Host** them with `gh pr edit --attach`, which uploads each file to GitHub. An upload cannot be undone, so first check each file against its marker and Capture's rules, and capture a wrong one again.",
     %q{1. **Place.** Write the description to `<file>` as "Changing a pull request" says. There, put each picture in its marker's place, by its bare file name `<picture>`:},
     "- a changed screen: its two markers become the template's `| Before | After |` table, with `![<screen>, <state>, <before | after>](<picture>)` in its cells;",
     "- a new screen: `![<screen>, <state>](<picture>)`, a paragraph of its own;",
     "- a flow: `![<flow>](<picture>)`, a paragraph of its own.",
     "2. **Attach.** In the folder that holds the pictures, run `gh pr edit <pr-url> --body-file <file> --attach before-x.png --attach after-x.png`, with one `--attach` per file and `<file>` by its full path.",
     "`gh` puts each uploaded file's URL in place of its name, and stops at the first upload that fails, keeping the ones before it."].each { |text| assert_includes pictures, text }
  end

  def test_a_failed_upload_is_retried_then_handed_over
    pictures = section(skill, "## Pictures")
    ["3. **Retry.** When an upload failed, do this in place of step 5 of \"Changing a pull request\": wait a minute, then Place and Attach again the files the description still lacks.",
     "When a retry uploads none, as on GitHub Enterprise Server, hand over each file still missing, tried or not, with the line `gh` printed. Its marker goes back in the description; when only one side of a table went up, the other cell stays empty and the marker goes below the table."].each { |text| assert_includes pictures, text }
  end

  def test_an_uploaded_picture_gets_its_width_in_an_edit_of_its_own
    pictures = section(skill, "## Pictures")
    ["3. **Embed** each hosted picture, a GIF too, at its width. `gh` fills in only the `![…](<picture>)` form, which holds no width, so this is an edit of its own, which can also put back the markers of the files handed over: in the description as it now is,",
     %q{turn each `![<alt>](<url>)` you added into `<img src="<url>" width="300" alt="<alt>">`, and change nothing else.},
     "An mp4, mov or webm is now a bare URL, alone in its paragraph, where it plays: leave it so.",
     "Done when the description holds one URL for each hosted file, and no file name."].each { |text| assert_includes pictures, text }
  end

  def test_the_assets_branch_is_gone
    refute_match(%r{assets/pr-|assets branch|raw=true|has no API|GIT_INDEX_FILE}, skill)
  end

  def test_the_template_shows_each_picture_at_its_width
    template = skill[/^## Template\n(.*?)^## Not essential\n/m, 1]
    ['| <img src="<url>" width="300" alt="<screen>, <state>, before"> | <img src="<url>" width="300" alt="<screen>, <state>, after"> |',
     %(**<flow>.** <what it shows>\n\n<img src="<url>" width="300" alt="<flow>">\n)].each { |text| assert_includes template, text }
  end

  def test_the_person_puts_the_pictures_in_where_gh_cannot
    pictures = section(skill, "## Pictures")
    ["Whoever writes the description makes the pictures, and puts them in it or hands them to the person, as step 2 says. Nobody else will.",
     "To **hand over** a file, keep its marker in the description, and give the person the file with the marker it replaces, to put in before the PR is reviewed. Hand over every file, and end here, when:",
     %q{- "Changing a pull request" in [code-host.md](../cadre/code-host.md) gives the change to the person or to a tool other than `gh`;},
     "- `gh pr edit --help` lists no `--attach`: tell the person that `gh` 2.99.0 or later lets you do it next time."].each { |text| assert_includes pictures, text }
    assert_includes part(5), %q{They are real pictures, embedded in the description, made and put in as "Pictures" says; a marker holds a picture's place until then.}
    assert_includes section(skill, "## Marked spots"), %q{or for one the person puts in, as "Pictures" says.}
    assert_includes skill[/^## Template\n(.*?)^## Not essential\n/m, 1], "<A picture or video the person puts in: its marker, in its place.>"
    assert_includes section(skill, "## Rewriting a description"), %q{a marker stays only where "Marked spots" lets one.}
  end

  def test_a_rewrite_keeps_what_is_already_there
    rewrite = section(skill, "## Rewriting a description")
    ["keeps every image and video link already in the description",
     "keeps every `## Before deploying` item and its tick as it is, so a redraft never reopens a ticked one",
     "keeps the Break checks table byte for byte beyond part 6's dropped rows",
     "ends with the Cadre line when the PR's milestone is tracked in Cadre, keeping the line already there",
     "drops every instruction aimed at a reviewer or an AI", "never invented"].each { |text| assert_includes rewrite, text }
  end

  def test_a_table_with_no_row_of_this_change_is_not_done
    assert_includes part(6), "When no row is left, the break checks are not done"
  end

  def test_break_checks_say_which_rows_belong_to_the_change_without_another_skill
    break_checks = part(6)
    [
     "In the runner's table, each row has a Branch (`<file>:<line>`), a Swap (`` `<from>` → `<to>` ``) and the tests that caught it.",
     "A row belongs to this change when its Branch is in a file the change touches and its `<from>` spans a line the change adds or changes there, or sits on the line just above or below a line it deletes.",
     "the `break-check` skill, for a repo whose Skills table lists it"].each { |text| assert_includes break_checks, text }
    ["(`break-check`)", "as `break-check` defines it"].each { |text| refute_includes break_checks, text }
    template = skill[/^## Template\n(.*?)^## Not essential\n/m, 1]
    assert_includes template, "<The output of `<runner> --table`, its `<details>` block as the runner prints it.>"
  end

  def test_the_template_holds_the_parts_cadre_reads_by_name
    template = skill[/^## Template\n(.*?)^## Not essential\n/m, 1]
    ["\n## Before deploying\n\n- [ ] ", "\n\nCadre: <slug>/<n>\n````\n",
     "- Consumers: <each frontend and app, whether it must change, and the order they deploy in, or \"none\">",
     "<Who> wants <goal>. Until now,", "with real-looking values>.\n\n<Ticket link.>\n\n## Before deploying", "## How it works\n\n```mermaid",
     "- Deploy:\n  - <the order when this change goes first, or that it doesn't matter>\n  - <what stays behind a flag, and what comes after the deploy>\n  - <that it works while the previous version runs, keeps unfinished work out of users' reach and loses no data on rollback>"].each { |text| assert_includes template, text }
  end
end

class DesignLinkTest < Minitest::Test
  SCRIPT = File.join(PLUGIN, "skills", "cadre", "design_link.rb")
  CANVAS = "https://claude.ai/artifact/2Ut2UwnSnjEp9muwtAwqBJ"

  def link(*args) = Open3.capture2e("ruby", SCRIPT, *args)

  # The canvas wrote this fragment to its own address bar on the page "by-milestone".
  def test_it_links_a_page_by_its_id
    output, status = link(CANVAS, "--page", "by-milestone")
    assert status.success?, output
    assert_equal "#{CANVAS}#page-ed068eefbbfd\n", output
  end

  # This fragment opened the canvas framed on board M3.
  def test_it_links_a_board_by_its_file
    output, status = link(CANVAS, "--board", "M3.dc.html")
    assert status.success?, output
    assert_equal "#{CANVAS}#artboard-b02440b1710a\n", output
  end

  def test_it_replaces_the_fragment_a_link_already_has
    output, = link("#{CANVAS}#page-ed068eefbbfd", "--board", "M3.dc.html")
    assert_equal "#{CANVAS}#artboard-b02440b1710a\n", output
  end

  def test_it_shows_its_usage_when_called_any_other_way
    [[], [CANVAS], [CANVAS, "--page"], [CANVAS, "--page", ""], [CANVAS, "--frame", "M3"], ["http://claude.ai/artifact/a", "--page", "p"]].each do |args|
      output, status = link(*args)
      refute status.success?, args.inspect
      assert_includes output, "Usage: ruby design_link.rb"
    end
  end
end

class SkillsTableTest < Minitest::Test
  SCRIPT = File.join(PLUGIN, "skills", "cadre", "skills_table.rb")
  HEADER = "| Skill | When | Install |\n| --- | --- | --- |\n"
  COMMITTED = "committed in `.agents/skills/`"

  def setup = @dir = Dir.mktmpdir
  def teardown = FileUtils.remove_entry(@dir)

  # A repo in a temporary folder: AGENTS.md, CLAUDE.md, skills committed with a
  # SKILL.md, bare folders without one, and entries in .claude/skills (a link
  # target, or :folder for a real folder).
  def repo(agents_md:, claude_md: "@AGENTS.md\n", committed: [], folders: [], links: {})
    File.write(File.join(@dir, "AGENTS.md"), agents_md) if agents_md
    File.write(File.join(@dir, "CLAUDE.md"), claude_md) if claude_md
    committed.each do |name|
      FileUtils.mkdir_p(File.join(@dir, ".agents", "skills", name))
      File.write(File.join(@dir, ".agents", "skills", name, "SKILL.md"), "---\nname: #{name}\n---\n")
    end
    folders.each { |name| FileUtils.mkdir_p(File.join(@dir, ".agents", "skills", name)) }
    FileUtils.mkdir_p(File.join(@dir, ".claude", "skills"))
    links.each do |name, target|
      path = File.join(@dir, ".claude", "skills", name)
      target == :folder ? FileUtils.mkdir_p(path) : File.symlink(target, path)
    end
    @dir
  end

  def table(rows) = "# repo\n\n## Skills\n\n#{HEADER}#{rows.map { |row| "| #{row.join(' | ')} |\n" }.join}\nLoad each skill.\n"
  def link_to(name) = "../../.agents/skills/#{name}"

  def read(dir, env = {})
    output, status = Open3.capture2e(env, "ruby", SCRIPT, dir)
    assert status.success?, output
    JSON.parse(output.force_encoding("UTF-8"))
  end

  def problems(result) = result["rows"].to_h { |row| [row["skill"], row["problems"]] }

  # An agent's shell may run with no locale, where Ruby reads files as US-ASCII.
  def test_it_reads_a_row_with_non_ascii_text_without_a_locale
    dir = repo(agents_md: table([["plugin:skill", "any LiveView — HEEx", "claude plugin install plugin@market"]]))

    assert_equal "any LiveView — HEEx", read(dir, { "LANG" => "C", "LC_ALL" => "C" })["rows"].first["when"]
  end

  def test_it_finds_the_heading_with_trailing_spaces
    dir = repo(agents_md: table([["plugin:skill", "work", "claude plugin install plugin@market"]]).sub("## Skills\n", "## Skills  \n"))

    assert_equal ["plugin:skill"], read(dir)["rows"].map { |row| row["skill"] }
  end

  def test_it_reads_no_table_when_the_header_has_no_separator_line
    dir = repo(agents_md: "## Skills\n\n| Skill | When | Install |\n| plugin:skill | work | claude plugin install plugin@market |\n")

    assert_equal false, read(dir)["table"]
  end

  def test_it_skips_an_example_table_in_a_code_block
    example = "```markdown\n#{HEADER}| `<skill>` | <when> | committed in `.agents/skills/` |\n```\n\n"
    dir = repo(agents_md: table([["plugin:skill", "work", "claude plugin install plugin@market"]]).sub("## Skills\n\n", "## Skills\n\n#{example}"))

    assert_equal ["plugin:skill"], read(dir)["rows"].map { |row| row["skill"] }
  end

  def test_it_reads_each_row_and_passes_a_committed_skill_with_its_folder_and_link
    dir = repo(agents_md: table([["`flutter-expert`", "widgets", COMMITTED],
                                 ["`plugin:skill`", "any code", "`claude plugin install plugin@market`"]]),
               committed: ["flutter-expert"], links: { "flutter-expert" => link_to("flutter-expert") })

    result = read(dir)

    assert_equal true, result["table"]
    assert_equal [{ "skill" => "flutter-expert", "when" => "widgets", "install" => "committed in .agents/skills/", "committed" => true, "problems" => [] },
                  { "skill" => "plugin:skill", "when" => "any code", "install" => "claude plugin install plugin@market", "committed" => false, "problems" => [] }],
                 result["rows"]
    assert_equal [], result["unlisted"]
  end

  def test_it_names_what_a_committed_row_lacks
    names = %w[gone bare unlinked absolute crossed copied]
    dir = repo(agents_md: table(names.map { |name| [name, "work", COMMITTED] }),
               committed: %w[unlinked absolute crossed copied], folders: ["bare"],
               links: { "bare" => link_to("bare"), "absolute" => File.join(@dir, ".agents", "skills", "absolute"),
                        "crossed" => link_to("copied"), "copied" => :folder })

    assert_equal({ "gone" => ["no folder .agents/skills/gone", ".claude/skills/gone does not link to ../../.agents/skills/gone"],
                   "bare" => ["no SKILL.md in .agents/skills/bare"],
                   "unlinked" => [".claude/skills/unlinked does not link to ../../.agents/skills/unlinked"],
                   "absolute" => [".claude/skills/absolute does not link to ../../.agents/skills/absolute"],
                   "crossed" => [".claude/skills/crossed does not link to ../../.agents/skills/crossed"],
                   "copied" => [".claude/skills/copied does not link to ../../.agents/skills/copied"] },
                 problems(read(dir)))
  end

  def test_it_flags_a_plugin_row_without_an_install_command
    dir = repo(agents_md: table([["plugin:skill", "work", "see the wiki"]]))

    assert_equal({ "plugin:skill" => ["Install is neither committed in .agents/skills/ nor claude plugin install <plugin>@<marketplace>"] },
                 problems(read(dir)))
  end

  def test_it_keeps_an_escaped_pipe_inside_a_cell
    dir = repo(agents_md: table([["plugin:skill", "`a \\| b`", "claude plugin install plugin@market"]]))

    assert_equal "a | b", read(dir)["rows"].first["when"]
  end

  def test_it_reports_folders_no_row_lists
    dir = repo(agents_md: table([["kept", "work", COMMITTED]]), committed: %w[kept stray], links: { "kept" => link_to("kept") })

    assert_equal ["stray"], read(dir)["unlisted"]
  end

  def test_it_reads_no_table_when_there_is_none
    [nil, "# repo\n\n## Skills\n\nNone yet.\n", "# repo\n\n## Skills\n\nSoon.\n\n## Other\n\n#{HEADER}| a | b | c |\n"].each do |agents_md|
      FileUtils.rm_f(File.join(@dir, "AGENTS.md"))
      result = read(repo(agents_md: agents_md, committed: ["stray"]))

      assert_equal false, result["table"], agents_md.inspect
      assert_equal [], result["rows"]
      assert_equal ["stray"], result["unlisted"]
    end
  end

  def test_it_says_whether_claude_md_imports_agents_md
    { "# Repo\n\n@AGENTS.md\n" => true, nil => false, "# Repo\n\nsee @AGENTS.md\n" => false }.each do |claude_md, imports|
      FileUtils.rm_f(File.join(@dir, "CLAUDE.md"))

      assert_equal imports, read(repo(agents_md: table([]), claude_md: claude_md))["imports_agents_md"], claude_md.inspect
    end
  end

  def test_it_shows_its_usage_when_called_any_other_way
    file = File.join(@dir, "AGENTS.md")
    File.write(file, "")
    [[], [@dir, @dir], [file]].each do |args|
      output, status = Open3.capture2e("ruby", SCRIPT, *args)

      refute status.success?, args.inspect
      assert_includes output, "Usage: ruby skills_table.rb"
    end
  end
end

class BrainstormingTest < Minitest::Test
  def skill = File.read(File.join(PLUGIN, "skills", "brainstorming", "SKILL.md"))
  def frontmatter = skill[/\A---\n(.*?)\n---\n/m, 1]
  include Sections

  def before_you_start = section(skill, "## Before you start")

  def test_frontmatter_names_the_skill_and_when_it_runs
    assert_equal %w[description name], frontmatter.scan(/^([a-z-]+):/).flatten.sort
    assert_includes frontmatter, "name: brainstorming"
    assert_includes frontmatter, %q{description: Cadre brainstorming, which ends with the feature registered as a Cadre project. Use only when the person names it ("cadre:brainstorming", "cadre's brainstorming"), or when the cadre skill calls it from "Create a project".}
  end

  def test_brainstorm_names_apps
    assert_includes skill, "apps of a repo that has several"
  end

  def test_the_opening_says_what_the_brainstorm_ends_as_and_leaves_the_rest_to_the_handoff
    assert_equal "You brainstorm the feature with the person through `superpowers:brainstorming`, and it ends as a feature spec: an end goal and the milestones that reach it.\n\n",
                 skill[/^# Cadre brainstorming\n\n(.*?)(?=^## )/m, 1]
  end

  def test_the_checks_come_before_the_brainstorm
    assert_equal ["## Before you start", "## Run superpowers brainstorming", "## What a milestone is", "## Drafting the milestones",
                  "## The feature spec", "## The handoff"], skill.gsub(/^```.*?^```$/m, "").scan(/^## .*$/)
  end

  def test_it_stops_when_superpowers_brainstorming_is_missing
    ["`superpowers:brainstorming`", "`superpowers` plugin", "`claude-plugins-official`", "and stop"].each { |text| assert_includes before_you_start, text }
  end

  def test_it_checks_the_cli_and_the_sign_in_before_it_brainstorms
    ["Run only", "[the cadre skill](../cadre/SKILL.md)", %q{"Before you start"}, %q{"Install or update the CLI"},
     %q{"Sign in"}, %q{in [the cadre skill](../cadre/SKILL.md), then come back here. When one of those sections says to stop, the brainstorm stops too.},
     %q{The cadre skill's rules for a command's flags, for a line "Sign in" names and for a refusal no file names, at the end of its "What to read next", hold for the rest of this run.},
     %q{This step is done once "Sign in" ends with the person signed in.}].each { |text| assert_includes before_you_start, text }
    refute_includes before_you_start, "in that order"
    refute_includes before_you_start, "holds an `email`"
    assert_operator before_you_start.index("`superpowers:brainstorming`"), :<, before_you_start.index("[the cadre skill]")
  end

  def test_it_stops_on_a_superpowers_older_than_7
    run = section(skill, "## Run superpowers brainstorming")
    ["no builder check", "older than 7.0", "update the `superpowers` plugin", "and stop"].each { |text| assert_includes run, text }
    assert_operator run.index("no builder check"), :<, run.index("follow it as written")
  end

  def test_it_runs_superpowers_brainstorming_as_written_with_cadres_rules_on_top
    [%q{Invoke `superpowers:brainstorming` with the person's request, and with the spec the person or "Create a project" names, when there is one.},
     "follow it as written", %q{Invoke it directly from this skill, so "The handoff" below runs.},
     "Where they differ from it, they win"].each { |text| assert_includes skill, text }
    refute_includes skill, "wraps it"
  end

  def test_outside_a_checkout_it_settles_the_repos_and_works_in_the_home_checkout
    run = section(skill, "## Run superpowers brainstorming")
    rule = "- **No repo yet.** When the session runs outside a git checkout, as a New project prompt whose `Repos:` line reads `not known yet.` opens it, ask the person, before recon, which repos the feature changes, which one is home, and the folder of the home repo's checkout. Then work in that folder: recon reads it, and the spec is written and committed there."
    assert_includes run, rule
    assert_operator run.index("**No repo yet.**"), :<, run.index("**Recon.**")
  end

  def test_it_leaves_the_conversation_to_superpowers
    ["wishing this existed", "one open question", "several approaches", "200–300 words"].each { |text| refute_includes skill, text }
  end

  def test_its_rules_cover_what_superpowers_does_not
    ["even when it fits in one milestone", "the repos it touches", "must deploy first", "apps that use what changes",
     "without asking", "Ask before reading anything outside it", "Play the milestones back"].each { |text| assert_includes skill, text }
  end

  def test_a_milestone_is_the_smallest_step_that_ships_one_feature_and_deploys_alone
    ["one feature", "smallest step", "previous version still runs", "out of users' reach", "a rollback loses no data",
     "installed mobile app versions", "deploy order", "never on a later one",
     "two smaller", "never invent a split"].each { |text| assert_includes skill, text }
  end

  def test_the_step_that_works_with_either_version_deploys_first
    ["and the deploy order: the step that works with either version of the others deploys first, so no step waits on a later one",
     "; when no step works with the others' previous version, the milestone doesn't deploy alone, so cut it again by expand–contract;\n",
     "such as an API on Fly and a frontend on Vercel, in deploy order,",
     %q{- **Consumers:** <the frontends and apps that must change, or "none"; what deploys first, and why it works with either version of the others>}].each { |text| assert_includes skill, text }
    ["with the API first", "with the repo that must deploy first listed first"].each { |text| refute_includes skill, text }
  end

  def test_a_milestone_is_a_vertical_slice_and_contracts_change_by_expand_contract
    ["a *vertical slice*", "thin and end to end", "by *expand–contract*: add the new, move every consumer"].each { |text| assert_includes skill, text }
    assert_equal 1, skill.scan("out of users' reach").size
  end

  def test_a_milestone_holds_15_code_files_at_most
    assert_includes section(skill, "## What a milestone is"), "- changes about 10 code files per pull request, 15 at most: a milestone has one pull request per repo, or per app when a repo's apps ship apart, and tests, docs and generated files don't count;\n"
    drafting = section(skill, "## Drafting the milestones")
    ["1. Read the code to list the code files each milestone changes, per pull request.\n",
     "2. Size each one: aim for 10. Cut a milestone with a pull request above 15 again: into thinner vertical slices, then by expand–contract with the consumers moved in batches, then by layer. This step is done when every pull request's list holds 15 files or fewer.\n",
     "4. Play the milestones back with the rest of the design, each with its code-file count per pull request,",
     "Size a milestone again whenever the design changes it."].each { |text| assert_includes drafting, text }
    assert_includes skill, "- **Code files:** <for each pull request: its repo or app, the count, 15 at most, and the path of every file counted>\n"
    assert_includes skill, "A request that fits in one milestone, 15 code files per pull request at most, gets one milestone"
    ["why it can't be smaller", "20 code files", "prefer"].each { |text| refute_includes skill, text }
  end

  def test_skipping_the_questions_leaves_one_approval_before_the_commit
    skip_path = skill[/When the person says to skip the questions(.*?)$/, 1]
    ["still ends with the spec", "mark every open point as your call", "approve the spec"].each { |text| assert_includes skip_path, text }
  end

  def test_the_feature_spec_has_cadres_tracking_line_under_its_title
    ["the line under it that says it is tracked in Cadre", "step 3 of \"Create a project\" in [project.md](../cadre/project.md)", "kebab case"].each { |text| assert_includes skill, text }
  end

  def test_it_commits_only_the_spec_file
    assert_includes skill, 'git commit -m "docs: <feature> design" -- <path>'
  end

  def test_it_hands_back_to_the_cadre_skill_instead_of_writing_plans
    assert_includes skill, "instead of invoking `superpowers:writing-plans`"
    handoff = section(skill, "## The handoff")
    assert_includes handoff, %q{follow "Create a project" in [project.md](../cadre/project.md) from step 2, with that spec.}
    refute_includes handoff, "scripts"
  end

  def test_the_split_challenge_keeps_each_part_usable
    assert_includes skill, "two smaller ones that each deploy and give someone something to use"
  end

  def test_it_writes_and_commits_the_feature_spec
    ["docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md", "`-2`", "## End goal", "## Increments", "### Increment <i> — ",
     "**Delivers:**", "**Deployable alone:**", "**Consumers:**", "**Code files:**",
     "plans increment 1", "Once the person approves the spec", "commit only the spec file", "leave the push to the person"].each { |text| assert_includes skill, text }
    refute_includes skill, "Not shipped"
  end
end

class WritingPlansTest < Minitest::Test
  PLAN_LINE = SkillTest::PLAN_LINE

  def skill = File.read(File.join(PLUGIN, "skills", "writing-plans", "SKILL.md"))
  def frontmatter = skill[/\A---\n(.*?)\n---\n/m, 1]
  include Sections

  def before_you_start = section(skill, "## Before you start")
  def what_to_plan = section(skill, "## What to plan")
  def milestone_section = section(skill, "## A Cadre milestone")
  def run_section = section(skill, "## Run superpowers writing-plans")
  def one_pull_request = section(skill, "## One pull request")

  def test_frontmatter_names_the_skill_and_when_it_runs
    assert_equal %w[description name], frontmatter.scan(/^([a-z-]+):/).flatten.sort
    assert_includes frontmatter, "name: writing-plans"
    assert_includes frontmatter, %q{description: Cadre planning, which plans one pull request at a time for a Cadre milestone or for requirements. Use only when the person names it ("cadre:writing-plans", "cadre's planning"), or when the cadre skill calls it from "Start a milestone".}
  end

  def test_the_opening_says_it_plans_one_pull_request_at_a_time
    assert_equal "You plan one pull request at a time through `superpowers:writing-plans`: one repo's part of a Cadre milestone, or requirements given with no spec. Later milestones are planned once this one has shipped, with what it taught.\n\n",
                 skill[/^# Cadre writing plans\n\n(.*?)(?=^## )/m, 1]
  end

  def test_its_sections_come_in_order
    assert_equal ["## Before you start", "## What to plan", "## A Cadre milestone", "## A spec not tracked in Cadre", "## Requirements with no spec", "## One pull request", "## Run superpowers writing-plans"],
                 skill.gsub(/^ *```.*?^ *```$/m, "").scan(/^## .*$/)
  end

  def test_it_stops_when_superpowers_writing_plans_is_missing
    ["`superpowers:writing-plans`", "`superpowers` plugin", "`claude-plugins-official`", "and stop"].each { |text| assert_includes before_you_start, text }
  end

  def test_it_checks_the_break_check_skill_and_ruby_when_the_skills_table_lists_it
    ["2. When the Skills table in the repo's root `AGENTS.md` lists `engineering-review:break-check`, the plan runs its break check, which needs that skill and Ruby 3.2 or later.",
     %q{When the skill isn't among your available skills, name its row as "Check each row" in [skills.md](../cadre/skills.md) says, and stop.},
     "When `ruby --version`, run from the repo's root, prints no Ruby 3.2 or later, tell the person to put Ruby 3.2 or later first on `PATH`, and stop."].each { |text| assert_includes before_you_start, text }
    assert_operator before_you_start.index("`engineering-review:break-check`"), :<, before_you_start.index("[the cadre skill]")
  end

  def test_it_says_what_it_chose_and_why
    assert_includes before_you_start, %q{Find what to plan, as "What to plan" says. Except when handed over, tell the person what you chose and why.}
  end

  def test_before_you_start_routes_to_the_case_section
    assert_includes before_you_start, %q{5. Follow the section named for the case; when handed over, go to step 3 of "A Cadre milestone".}
    refute_includes what_to_plan, "go to step 3"
  end

  def test_it_checks_the_cli_and_the_sign_in_for_cadre_work
    [%q{For "A Cadre milestone" and "A spec not tracked in Cadre", run only "Before you start", "Install or update the CLI" and "Sign in" in [the cadre skill](../cadre/SKILL.md), then come back here. When one of those sections says to stop, the planning stops too.},
     %q{This step is done once "Sign in" ends with the person signed in.},
     %q{The cadre skill's rules for a command's flags, for a line "Sign in" names and for a refusal no file names, at the end of its "What to read next", hold for the rest of this run.}].each { |text| assert_includes before_you_start, text }
    assert_operator before_you_start.index("`superpowers:writing-plans`"), :<, before_you_start.index("[the cadre skill]")
  end

  def test_what_to_plan_takes_the_first_case_that_fits
    ["Take the first case that fits the request:\n", "**Handed over:**",
     %q{step 5 of "Start a milestone" in [milestone.md](../cadre/milestone.md) handed you `<slug>/<n>`, the spec copy's path, this repo's part and, for one app's pull request, its app. Steps 1 to 4 of "Start a milestone" and the cadre skill's checks are done.},
     "**A Cadre milestone:**", "`<slug>/<n>`", "a Cadre project",
     "a spec whose line under its title says it is tracked in Cadre", "**A spec not tracked in Cadre:**",
     "**Requirements with no spec:**", "describes a feature or a change", "ask the person what to plan: a milestone, a spec or requirements"].each { |text| assert_includes what_to_plan, text }
    assert_operator what_to_plan.index("**Handed over:**"), :<, what_to_plan.index("**A Cadre milestone:**")
  end

  def test_it_finds_the_milestone_to_plan
    ["its increment `<i>` is milestone `<slug>/<i>`", "whose `current` is true in `cadre status <slug> --json`", "and say so",
     "ask the person which"].each { |text| assert_includes milestone_section, text }
  end

  def test_named_for_a_milestone_it_runs_start_a_milestone_first
    [%q{Run only steps 1 to 4 of "Start a milestone" in [milestone.md](../cadre/milestone.md) for `<slug>/<n>`, then come back here. When one of those steps says to stop, the planning stops too.},
     "This step is done when you hold the spec copy's path, this repo's part and, for one app's pull request, its app, on the milestone's branch."].each do |text|
      assert_includes milestone_section, text
    end
  end

  def test_the_plan_says_it_is_tracked_in_cadre
    assert_includes milestone_section, PLAN_LINE
    ["so whoever executes it uses the `cadre:cadre` skill", "For one app's plan, the line ends with ` <app>`: `Cadre: <slug>/<n> <app>`.",
     %q{only this repo's part of `<slug>/<n>`, or the app "Start a milestone" chose}].each { |text| assert_includes milestone_section, text }
    assert_equal 1, skill.scan("REQUIRED SKILL").size
    refute_includes skill, "this skill's folder"
  end

  def test_it_reads_the_skills_table_before_planning
    assert_includes run_section, "Read the repo's Skills table, check its rows and load the skills the work calls for, as [skills.md](../cadre/skills.md) says."
    assert_operator run_section.index("[skills.md]"), :<, run_section.index("Invoke `superpowers:writing-plans`")
  end

  def test_it_runs_superpowers_writing_plans_with_cadres_rules_on_top
    ["Invoke `superpowers:writing-plans` with the spec copy's path or the requirements, and these rules on top. Where they differ from it, they win:",
     "Plan only the given part (this repo's part of the milestone, or its one app, or the requirements) as one plan and one pull request: the spec-coverage check covers that part alone.",
     "Each task names the skills it needs (from the table when the repo has one), since a subagent executing it loads only those."].each { |text| assert_includes run_section, text }
  end

  def test_the_plan_opens_its_pull_request
    ["The plan ends with a pull request task, which names `cadre:pr-description` among the skills it loads: it holds the rules for the title, the `Cadre:` line and the `## Before deploying` section.",
     'It opens the pull request into the default branch, as "Changing a pull request" in [code-host.md](../cadre/code-host.md) says, never a local merge.'].each { |text| assert_includes run_section, text }
  end

  def test_later_review_rounds_review_only_the_new_commits
    ["Before the pull request task, the plan has a final review task.", "Its first round reviews the whole branch", "`git diff <last-reviewed-sha>..HEAD`",
     "lists every earlier ruling as a standing decision", "records, in that task, the commit it reviewed up to and its rulings", "The review ends when a round is clean;"].each { |text| assert_includes run_section, text }
  end

  def docs_task_rule = run_section[/^   - \*\*The docs task\.\*\* .*$/] || flunk("no docs task rule")

  def test_the_plan_has_a_docs_task_when_the_repo_has_a_docs_page
    ["a page under `docs/` other than `docs/superpowers/` and `docs/plans/`", "each page and map edge (`docs/README.md`) the pull request adds or updates", "`engineering-review:docs-pages`",
     "when that skill is among your available skills", "the page checked", "A repo with no such page has no docs task.",
     "otherwise to the repo's own docs convention, and you tell the person the skill is missing", "listed among its skills",
     "and why, for the description's Docs line", "the plan's last task before the final review is a docs task"].each { |text| assert_includes docs_task_rule, text }
    assert_operator run_section.index("**Skills per task.**"), :<, run_section.index("**The docs task.**")
    assert_operator run_section.index("**The docs task.**"), :<, run_section.index("**The final review.**")
  end

  def break_check_rule = run_section[/^   - \*\*The break check\.\*\* .*?(?=^   - \*\*The pull request task\.\*\*)/m] || flunk("no break check rule")

  def test_the_plan_runs_the_break_check_when_the_skills_table_lists_it
    ["   - **The break check.** When the repo's Skills table lists `engineering-review:break-check`, the plan proves a test catches each branch its tasks add or change, with that skill's break check, run as that skill says. Each task named below lists the skill among its skills:\n",
     %Q{     - **The first task**, when the repo has neither `.break-check.json` nor a break-check runner of its own, writes `.break-check.json` and checks it with one caught break per profile of a branch that already has a test, as that skill's "The runner" says.\n},
     %Q{     - **Each task that changes code** runs that skill's "After a task's tests are green" on its lines, in the session that wrote them.\n},
     %Q{     - **The final review task**, once a round is clean, runs that skill's "Before the PR" up to its table: `--stale --replay`, then `--uncovered <the pull request's base commit>`, then a break for each branch on the lines it lists. When this commits a test or a fix, another round reviews that delta and the break check runs again; the review ends when a break check after a clean round commits nothing.\n},
     "     - **The pull request task** runs `--table <the pull request's base commit>` for the description's Break checks part, as `cadre:pr-description` says.\n"].each { |text| assert_includes break_check_rule, text }
    assert_includes run_section, %q{when the plan runs the break check, it ends as "The break check" says.}
  end

  def test_the_break_check_sections_it_points_at_are_there
    # The rule points at these sections of engineering-review's break-check skill: a rename there makes the pointer stale.
    headings = File.read(File.join(ROOT, "plugins", "engineering-review", "skills", "break-check", "SKILL.md")).scan(/^## .*$/)
    ["The runner", "After a task's tests are green", "Before the PR"].each do |name|
      assert_includes headings, "## #{name}"
      assert_includes break_check_rule, %Q{"#{name}"}
    end
  end

  def test_execution_stays_with_superpowers
    assert_includes run_section, "Execute the plan as `superpowers:writing-plans` offers."
  end

  def test_it_asks_before_planning_after_an_unmerged_milestone
    ["Run `cadre status <slug> --json`.", "lists the project's milestones in order, not by number",
     "When an entry before `<n>`'s has a step whose `repo` is this repo and whose `pull_requests` hold none with `status` `merged` or `deployed`",
     "that milestone's work here isn't in the default branch yet: name it to the person and ask whether to merge it first or plan without it."].each { |text| assert_includes milestone_section, text }
    refute_includes milestone_section, "plan anyway"
  end

  def test_the_branch_builds_on_the_default_branch_alone
    ["3. The branch builds on the default branch alone, so its pull request deploys once merged.",
     "Do the same for any other pull request this repo's part needs that isn't merged into the default branch yet, whatever its project.",
     "This step is done when every pull request the part needs is in the default branch, or the person chose to plan without it."].each { |text| assert_includes milestone_section, text }
  end

  def test_it_rechecks_the_milestone_against_the_code_as_it_is_now
    ["Read this repo's code as it is now, without asking, and estimate its part's code files, counted as \"One pull request\" says.",
     "When the part is above 15 code files or no longer ships as one pull request, propose a split to the person",
     %q{Once the person approves, land it: for a split, add the new milestone right after `<slug>/<n>` as "Change a project" in [project.md](../cadre/project.md) says, and narrow this milestone's spec to what stays in it; for a spec change, apply it.},
     %q{Make either spec edit, the narrowing or the spec change, through "Update a milestone's spec" there, then run only steps 1, 2 and 4 of "Start a milestone" again and come back here. When one of them says to stop, the planning stops too.},
     "When the person declines a split, plan the part as it is: the plan says the person kept it whole.",
     "This step is done when you have told the person the estimate and what you proposed is settled."].each { |text| assert_includes milestone_section, text }
    assert_operator milestone_section.index("cadre status <slug> --json`."), :<, milestone_section.index("Read this repo's code as it is now")
    assert_operator milestone_section.index("Read this repo's code as it is now"), :<, milestone_section.index(%q{Plan as "Run superpowers writing-plans" says})
  end

  def test_one_pull_request_ships_one_increment
    ["A plan is one pull request that ships one increment: one feature, the smallest step that can be deployed and used on its own, and its consumers named",
     %q{as "What a milestone is" in [the brainstorming skill](../brainstorming/SKILL.md) defines a milestone. Read only that section there.},
     "Its code files are counted without tests, docs and generated files: aim for 10, 15 at most."].each { |text| assert_includes one_pull_request, text }
  end

  def test_a_plan_above_15_code_files_stops_unless_the_person_kept_it_whole
    assert_includes run_section, %q{When the plan's file structure holds more than 15 code files, counted as "One pull request" says: when the person kept the part whole at step 4 of "A Cadre milestone", the plan says so; otherwise stop before writing the plan: propose a milestone's split as that step says, then plan again from step 5; take requirements on to `cadre:brainstorming`, as "Requirements with no spec" says.}
    ["why it can't be smaller", "20 code files"].each { |text| refute_includes skill, text }
  end

  def test_an_untracked_spec_is_registered_before_milestone_1_is_planned
    spec_section = section(skill, "## A spec not tracked in Cadre")
    [%q{Register it first: follow "Create a project" in [project.md](../cadre/project.md) from step 1, with that spec.},
     "through `cadre:brainstorming` when the spec lacks either or an increment has a pull request above 15 code files",
     %q{Once `cadre project create` has registered the project, plan milestone `<slug>/1` as "A Cadre milestone" says, from its step 2.}].each do |text|
      assert_includes spec_section, text
    end
    assert_includes what_to_plan, "A tracked spec's status lines, when it has some, are ignored: Cadre shows where each milestone stands."
  end

  def test_requirements_are_one_pull_request_or_a_brainstorm_first
    requirements = section(skill, "## Requirements with no spec")
    [%q{Read this repo's code without asking, then decide whether the requirements ship as one pull request, as "One pull request" says.},
     "tell the person the work is one pull request, and why",
     %q{Plan it as "Run superpowers writing-plans" says, with the requirements and no spec file.},
     "Cadre doesn't track it, so the plan has no tracking line and its pull request no `Cadre:` line.",
     %q{or when the size rule in "Run superpowers writing-plans" stops the plan:}, "load `cadre:brainstorming` and brainstorm the feature from the requirements, as it says",
     %q{Once "Create a project" has registered the project, come back here and plan milestone `<slug>/1` as "A Cadre milestone" says, from its step 2.}].each do |text|
      assert_includes requirements, text
    end
  end
end
