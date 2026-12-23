# Zorg MemoryDB

**[Start here: build, clean install, or upgrade](adaptive/README.md)** · [Agent plan](adaptive/AGENTS.md) · [Component order](adaptive/manifest.json)

The 5.0 source profile brings adaptive recall to the public PostgreSQL schema. Build locally with Bash or have an agent follow the same commands. No release archive, database snapshot, bundled models or prebuilt service is needed. Use a fresh checkout. The profile runs a stdio MCP server for an agent and a separate learning worker. It does not require OpenClaw.

```bash
git clone https://github.com/StefRush2099/Zorg_MemoryDB.git
cd Zorg_MemoryDB
bash adaptive/zorg build "$HOME/zorg5-source"
```

Read the guide before connecting a database. Upgrading changes the recall API: clients must supply session context and query embeddings. This is a portable implementation of the adaptive behavior, not a dump of a private system. Test a clone first. It indexes active memory keys/values and retrieves operator rules; it does not automatically convert chat archives into training examples. Operate one trust domain per database.

## Earlier components

[4.1.8 repository guide](https://github.com/StefRush2099/Zorg_MemoryDB/blob/ed06210329496df1f90e998d64b621606aa00002/README.md) · [OpenClaw base](docs/openclaw-base.md) · [Screenshots](docs/screenshots.md) · [Change history](CHANGELOG.md) · [License](LICENSE)

The earlier OpenClaw, LAN Chat, mobile and npm projects retain their own versions. These are not the adaptive build path. Do not rerun a 4.x installer over the new functions. Do not install or restart the maintainer's active OpenClaw system for testing. External runtime acceptance is pending a separately supplied test host.
