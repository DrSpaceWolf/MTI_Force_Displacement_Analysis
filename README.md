# MTI Force/Displacement Analysis Script

MATLAB script for analyzing MTI compression data. Outputs Pass/Fail reports, flagged curves, and visual plots.
The `example_data` folder contains the intended structure with dummy `.dat` files in the 'data' subfolder formatted to match expected test data. These can be used to validate script functionality.
## Example Data

The `example_data` folder contains two manufacturing orders:
- **MO31215 1011457 DPS - Pass**: Contains only passing parts.
- **MO31456 PN1011457 DPS - Fails**: Contains parts with intentional failures.

This data mirrors the expected folder structure required for running the analysis script.



## Features
- Automatic zeroing of force and displacement
- Pass/Fail evaluation at 0.2" and 0.7"
- Work calculation and limits
- Flagged curve logging
- Clean output PDFs and CSVs

## Usage
1. Run the script in MATLAB
2. Select your working directory (must contain a `data` folder)
3. Outputs are saved in a `Results` subfolder

## Version
**V5.0**

## Requirements
- MATLAB R2021b or newer recommended
