# Tiny Tapeout PDK Converter

`tt_convert.sh` migrates an existing Tiny Tapeout Verilog project between foundry templates. Tiny Tapeout uses SkyWater, Global Foundaries, and IHP. The template I first distributed was IHP. We are planning to send to Global Foundaries. 

## Requirements

- This should work without modifications on the Ubuntu Virtual Machines.  
- Bash, Git, and Python 3
- Internet access to download the official Tiny Tapeout templates
- An existing Tiny Tapeout Git repository with all tracked changes committed or stashed

## Usage

Download `tt_convert.sh` and open a terminal in the **project repository you want to convert**. Run:

```bash
bash /path/to/tt_convert.sh <source> <target>
```

Supported PDK arguments:

| Argument | Process |
| --- | --- |
| `ihp` | IHP SG13G2 (130 nm) |
| `gf` | GlobalFoundries GF180MCU (180 nm) |
| `sky` | SkyWater SKY130 (130 nm) |

For example, to convert from IHP to GF180 using a script saved in your Downloads directory:

```bash
bash ~/Downloads/tt_convert.sh ihp gf
```

If the script is in your project directory, use `bash tt_convert.sh ihp gf` instead.

## What changes?

The script downloads the official source and target templates and updates the development container, GitHub Actions workflows, physical design configuration, and gate-level simulation setup. It preserves the Verilog design, Python tests, and project metadata. Custom configuration overrides and obsolete files may require manual review.

## After conversion

1. Review the changes with `git diff` and check any warnings printed by the script.
2. Commit and push the changes to your respository, then check that the GDS build, precheck, and gate-level tests pass in GitHub Actions.

The script does not automatically commit or push changes.

### GDS viewer troubleshooting

If you have problems with the GDS viewer step of the workflow. 
In the repository's **Settings → Pages**, select **GitHub Actions** as the deployment source. The viewer is not required for fabrication.
