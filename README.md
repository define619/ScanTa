# ScanTa
ScanTa is an interactive Nmap helper script — providing a user-friendly workflow with target selection, scan types, NSE script selection, speed tuning, report generation, and history support.

#Features
1.Colored console output (success/warning/error clearly highlighted)
2.Single target or multiple targets from a file
3.Scan options: -sS, -sV, -O, -sU, -A, -Pn, -sC, custom flags
4.NSE (Nmap Scripting Engine) script selection with paging and pattern search
5.Port configuration: top-1000, custom list, range, or all (-p-)
6.Speed tuning: interactive --min-rate and --max-retries selection
7.Report generation: -oN, -oG, -oX, -oA with organized output in reports/
8.Scan history stored for reuse (~/.nmap_auto_history)
9.Basic stats parsing from greppable output (hosts, open ports, services)

#Requirements
1.Linux / macOS (or any OS with Bash and Nmap)
2.bash (POSIX-compatible shell)
3.nmap installed
4.Correct NMAP_SCRIPT_DIR for NSE scripts (usually /usr/share/nmap/scripts)

#License
MIT License
Author: Tawsin Hossain
Email: tawsinhossain156@gmail.com

#Installation
# Clone the repository
1.git clone <your-repo-url>
2.cd <your-repo>
3.chmod +x ScanTa_updated.sh
4.sudo apt update && sudo apt install nmap -y

#Quick Usage Example
./ScanTa_updated.sh

The script runs interactively with prompts:
For scan options, enter numbers like 1,2 or 5.
For NSE scripts, use patterns (e.g., http-*) or d for default scripts.
Reports are automatically saved in the reports/ folder.
Future Ideas
Cron/at based scheduling
More detailed parsing (CVEs, detected service versions)
JSON output for web dashboards
Dry-run mode (print command without executing)

#Security & Legal Disclaimer
This tool is for educational and authorized penetration testing only.
Do not scan systems without explicit permission. Unauthorized scanning may be illegal.
You are fully responsible for how you use this script.

#Contact
For issues, bug reports, or feature requests:
Email: tawsinhossain156@gmail.com
