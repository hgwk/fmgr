import Foundation

enum FmgrCLIUsage {
    static let versionString = "1.0.3"

    static let text = """
    fmgr \(versionString) — context-preserving macOS file manager CLI

    Usage:
      fmgr                                    Launch the GUI app
      fmgr [open] [path] [-n] [-s] [--from S] [--note M]
                                              Open path (-n new tab, -s other pane, optional inbox metadata)
      fmgr select [-n] [-s] [--from S] [--note M] <path>... | [-0] -
                                              Select items of one folder together; '-' reads paths from stdin
                                              (one per line, or NUL-delimited with -0)
      fmgr jump|j <query> [--list|--open] [-n N]
                                              Top frecency/bookmark match (e.g. cd "$(fmgr j work)")
      fmgr ws|workspaces [list] [--json]      List workspaces
      fmgr ws switch <target>                 Switch workspace by index, badge, or name
      fmgr switch <target>                    Shorthand for 'fmgr ws switch'
      fmgr ws new <name> [--badge <emoji>]    Create a workspace
      fmgr ws rename <target> <new-name>      Rename a workspace
      fmgr ws badge <target> <emoji|clear>    Set or clear a workspace badge
      fmgr ws rm <target>                     Delete a workspace
      fmgr bm|bookmarks [list] [--mark <tag>|--section <name>] [--ws <target> [--ws-exact]] [--details] [--json]
                                              List bookmarks (optionally filtered by --mark, --section, or --ws);
                                              --details adds mark, color, label, and section (tab-separated)
      fmgr bm add|rm [path] [--mark <tag> [--color <c>]|--section <name>] [--ws <target> [--ws-exact]]
                                              Add/tag or remove a bookmark (default: .); add also accepts --label <text|clear>
                                              for a short sidebar alias; --mark shows a trailing dot
                                              (--color: cobalt, green, orange, red, mint, purple, pink, gray, #RRGGBB, default)
                                              and preserves manual bookmarks when removed
                                              --ws: workspace by index, badge, or name (--ws-exact disables substring match)
      fmgr tabs [--all] [--json]              List open tabs (--all includes all workspaces)
      fmgr tab close [index]                  Close active tab (or 1-based tab index)
      fmgr tab pin                            Toggle pin on active tab
      fmgr tab reset                          Return pinned active tab to its home folder
      fmgr reopen                             Reopen last closed tab
      fmgr recent [-n N] [--json]             List recent visited folders
      fmgr current [--json]                   Show active GUI workspace, panes, and selection
      fmgr selection|sel [--null|-0|--json]   Print currently selected paths in GUI
      fmgr diff [-r] <dirA> <dirB> [--json]   Compare two directories (-r recursive subtree, --json)
      fmgr skill <setup|status|remove|show>   Set up AI agents to use fmgr (status accepts --json)
      fmgr --help | --version                 Show help or version

    Errors exit 1 with a message on stderr; with --json, stdout also gets {"error":"<message>"}.
    """
}
