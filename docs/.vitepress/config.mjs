import { defineConfig } from "vitepress";
import { withMermaid } from "vitepress-plugin-mermaid";

// DOCS_BASE wins when hosting under a subpath. Otherwise derive the Pages
// subpath from GITHUB_REPOSITORY; plain local builds stay at "/".
const repoBase = process.env.GITHUB_REPOSITORY
  ? `/${process.env.GITHUB_REPOSITORY.split("/")[1]}/`
  : null;
const base = process.env.DOCS_BASE || repoBase || "/";

export default withMermaid(
  defineConfig({
    title: "cassandra",
    description: "A Cassandra CQL v4 driver for Zig 0.17.",
    base,
    head: [
      ["link", { rel: "icon", href: `${base}favicon.svg` }],
      ["link", { rel: "stylesheet", href: `${base}fonts/fonts.css` }],
    ],
    markdown: {
      theme: { light: "catppuccin-latte", dark: "catppuccin-mocha" },
    },
    themeConfig: {
      nav: [
        { text: "Home", link: "/" },
        { text: "Guide", link: "/guide" },
        { text: "API", link: "/api" },
        { text: "Examples", link: "/examples" },
      ],
      sidebar: [
        { text: "Home", link: "/" },
        { text: "Guide", link: "/guide" },
        { text: "API", link: "/api" },
        { text: "Examples", link: "/examples" },
        {
          text: "Reference",
          items: [
            { text: "Architecture", link: "/architecture" },
            { text: "Operations", link: "/operations" },
          ],
        },
      ],
      socialLinks: [
        { icon: "github", link: `https://github.com/im-ng/cassandra.zig` },
      ],
    },
  }),
);
