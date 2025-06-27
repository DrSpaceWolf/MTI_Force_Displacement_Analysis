# MTI Force/Displacement Analysis Script

MATLAB script for analyzing MTI compression data. Outputs pass/fail reports, flagged curves, compiled datasets, and visual plots.

The `example_data` folder demonstrates the required folder structure and contains dummy `.dat` files formatted to match real test data. These can be used to validate script functionality.

## Example Data

The `example_data` folder contains two manufacturing orders:
- **MO31215 1011457 DPS - Pass**: Contains only passing parts.
- **MO31456 PN1011457 DPS - Fails**: Contains parts with intentional failures.

This data mirrors the expected folder structure for running the analysis script.

## Features
- Supports running **a single MO folder** or **batch processing multiple MO folders**
- Automatic zeroing of force and displacement with refined logic
- Pass/fail evaluation at 0.2" and 0.7" displacement
- Work calculation and evaluation at 0.7"
- Flagged curve reporting for:
  - Excessive displacement to reach 2 lbf
  - Excessive raw starting force
- Clean, exportable force vs. displacement and work vs. displacement PDFs
- Compiled output CSV containing force, displacement, and work data for all datasets
- Optional interactive highlighting of curves in MATLAB figures
- Full traceability of plotted curves using `UserData` tags


## Usage
1. Run the `.m` script in MATLAB
2. When prompted, select:
   - A single MO folder containing its own `data` subfolder, **or**
   - A parent directory containing multiple MO folders (each with their own `data` subfolder)
3. Outputs are saved to a `Results` folder created inside your selected working directory


## Version
**V5.0**

## Requirements
- MATLAB R2021b or newer recommended

## Changelog (V5.0 Highlights)
- Refined force and displacement zeroing logic
- Color-linked curve legends for both force and work plots
- Flagged curve logging expanded
- Compiled CSV output of all force, displacement, and work data
- Improved plot styling and export formatting
- Full traceability of plotted curves using `UserData` tags

