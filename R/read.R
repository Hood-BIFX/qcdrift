#' Read and Clean Mass Spectrometry Data
#'
#' @description This function reads a sheet from an Excel file containing mass spectrometry data,
#' handles duplicate metabolite names, and transforms the data into a long format.
#' It also adds injection order and identifies QC samples.
#'
#' @param filepath Path to the input file.
#' @param metadata Path to the file containing injection order and other metadata (default is `NULL` and ignored for `v1`).
#' @param sheet_name The name or index of the sheet to read. Defaults to 1.
#' @param qc_starts_with A character string prefix to identify QC samples. Defaults to 'QC'.
#' @param version Version number for different input formats (default is `NULL`). See details below.
#' 
#' @details
#' Version specifies which format the data follow to maintain backward compatability with past assays. When `NULL`, the file
#' type of `filepath` is checked: `v1` is used for excel files, and `v2` is used for csv files.
#' 
#' `v1` is an excel file with metabolite ID in the first column, followed by a column of data for each sample.
#' The first non-header row contains injection order for each sample (first column is labeled "IO").
#' See `system.file("extdata", "RawMassSpec.xlsx", package = "qcdrift")` for an example.
#' 
#' `v2` expects two csv files, the first with raw metebolite data (`filepath`) where first column is metabolite ID (exact name is ignored), 
#' with subsequent columns for each sample. Headers for the sample columns are sample names associated with the `Sample Name`
#' column of `metadata`. The metadata file (`metadata`) contains columns titled `Sample Name` (associated with column
#' headers in `filepath`) and `IO` containing injection order, followed by (optional) columns with additional metadata.
#' See `system.file("extdata", "toy_omics.csv", package = "qcdrift")` and 
#' `system.file("extdata", "toy_io.csv", package = "qcdrift")` for examples.
#'
#' @return A tibble in long format with columns: `metabolites`, `sample`, `abundance`, `io` (injection order), `qc`
#' (a boolean indicating if the sample is a QC sample), and other metadata columns defined in `metadata`.
#'
#' @examples
#' # Two csv files (v2)
#' filepath <- system.file("extdata", "toy_omics.csv", package = "qcdrift")
#' metadata <- system.file("extdata", "toy_io.csv", package = "qcdrift")
#' read_and_clean_data(filepath, metadata)
#' 
#' # Single excel file (v1)
#' read_and_clean_data(system.file("extdata", "RawMassSpec.xlsx", package = "qcdrift"))
#' 
#' @importFrom tools file_ext
#' @export
read_and_clean_data <- function(filepath, metadata = NULL, sheet_name = 1, qc_starts_with = 'QC', version = NULL)
{
  if(is.null(version))
  {
    if(tools::file_ext(filepath) == 'csv')
    {
      version <- 'v2'
    }else if(tools::file_ext(filepath) %in% c('xlsx', 'xls')){
      version <- 'v1'
    }else{
      stop('Unrecognized file type of `filepath`')
    }
  }

  if(version == 'v2')
    return(read_and_clean_data_v2(filepath, metadata, qc_starts_with))
  
  if(version == 'v1')
    return(read_and_clean_data_v1(filepath, sheet_name, qc_starts_with))
  
  stop("Unrecognized version number. Current versions include 'v2' (default) and 'v1'.")
}

#' @rdname read_and_clean_data
#' 
#' @importFrom dplyr mutate
#' @importFrom readxl read_excel
#' @importFrom tidyr pivot_longer
read_and_clean_data_v1 <- function(filepath, sheet_name, qc_starts_with)
{
  # --- STEP 1: READ DATA and HANDLE DUPLICATES (FINAL FIXED ALIGNMENT) ---
  # Read the entire sheet without header assumption
  full_data <- readxl::read_excel(filepath, sheet = sheet_name)

  # 1. Extract Sample Names and Injection Orders
  # These should exclude the first column (Metabolite Name).
  injection_orders <- as.numeric(full_data[1, -1])
  names(injection_orders) <- names(full_data)[-1]

  # drop injection order row
  full_data <- full_data[-1,]

  # 2. Process metabolite name column
  names(full_data)[1] <- 'metabolites'

  # Create UNIQUE metabolite names (e.g. "Alanine_1", "Alanine_2")
  tmp <- table(full_data$metabolites)
  tmp <- tmp[tmp > 1]

  if(length(tmp) > 0)
  {
    for(i in 1:length(tmp))
    {
      full_data$metabolites[full_data$metabolites == names(tmp)[i]] <- paste(names(tmp)[i], 1:tmp, sep = '_')
    }
  }

  # 3. Convert to long format
  full_data <- pivot_longer(full_data, -1, names_to = 'sample', values_to = 'abundance')

  # 4. Add injection order and identify QC samples
  full_data <- full_data|>
    mutate(io = injection_orders[sample],
           qc = grepl(paste0('^', qc_starts_with), sample))
  
  return(full_data)
}

#' @rdname read_and_clean_data
#' 
#' @importFrom dplyr mutate join_by left_join
#' @importFrom readr read_csv
#' @importFrom tidyr pivot_longer
read_and_clean_data_v2 <- function(filepath, metadata, qc_starts_with)
{
  # read in data
  omics <- read_csv(filepath)
  meta <- read_csv(metadata)

  # rename first column of omics and meta
  names(omics)[1] <- 'metabolites'
  names(meta)[1] <- 'sample'

  # Create UNIQUE metabolite names (e.g. "Alanine_1", "Alanine_2")
  tmp <- table(omics$metabolites)
  tmp <- tmp[tmp > 1]

  if(length(tmp) > 0)
  {
    for(i in 1:length(tmp))
    {
      omics$metabolites[omics$metabolites == names(tmp)[i]] <- paste(names(tmp)[i], 1:tmp, sep = '_')
    }
  }

  # Convert to long format and merge with meta
  full_data <- 
    pivot_longer(omics, -1, names_to = 'sample', values_to = 'abundance') |>

    mutate(qc = grepl(paste0('^', qc_starts_with), sample)) |>

    left_join(meta, by = join_by(sample == sample))

  return(full_data)
}