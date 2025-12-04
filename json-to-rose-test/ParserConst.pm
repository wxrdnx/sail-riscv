package ParserConst;

use strict;
use warnings;
use Exporter 'import';
our @EXPORT_OK = qw(
    $riscv_subsets
    $riscv_exts
    XLENBITS
    LOG2_XLENBITS
    XLEN_VAR
    LOG2_XLEN_VAR
    INDENT
    TEMP_VAR
    IS_UNSIGNED_VAR
    SIGNEDNESS_ATTR
    ITE_SIGNEDNESS
    WIDTH_BYTES_VAR
);

use Set::Scalar;

use constant {
    XLENBITS => 64,
    LOG2_XLENBITS => 6,
};

use constant {
    INDENT => 4,
    TEMP_VAR => "tmp",
    XLEN_VAR => "xlen",
    LOG2_XLEN_VAR => "log2_xlen",
    IS_UNSIGNED_VAR => "is_unsigned",
    WIDTH_BYTES_VAR => "width",
    SIGNEDNESS_ATTR => "signedness",
    ITE_SIGNEDNESS => -1,
};

#
# We are interested in the following riscv instruction subsets
#
our $riscv_subsets = Set::Scalar->new(
    "ZBS_IOP",
    #"UTYPE",
    #"JAL",
    #"BTYPE",
    #"ITYPE",
    #"SHIFTIOP",
    #"RTYPE",
    #"LOAD",
    #"STORE",
    #"ADDIW",
    #"RTYPEW",
    #"SHIFTIWOP",
    #"LOADRES",
    #"STORECON",
    #"AMO",
    #"MUL",
    #"DIV",
    #"REM",
    #"MULW",
    #"DIVW",
    #"REMW",
    #"C_NOP",
    #"C_ADDI4SPN",
    #"C_LW",
    #"C_LD",
    #"C_SW",
    #"C_SD",
    #"C_ADDI",
    #"C_JAL",
    #"C_ADDIW",
    #"C_LI",
    #"C_ADDI16SP",
    #"C_LUI",
    #"C_SRLI",
    #"C_SRAI",
    #"C_ANDI",
    #"C_SUB",
    #"C_XOR",
    #"C_OR",
    #"C_AND",
    #"C_SUBW",
    #"C_ADDW",
    #"C_J",
    #"C_BEQZ",
    #"C_BNEZ",
    #"C_SLLI",
    #"C_LWSP",
    #"C_LDSP",
    #"C_SWSP",
    #"C_SDSP",
    #"C_JR",
    #"C_JALR",
    #"C_MV",
    #"C_ADD",
    );

our $riscv_exts = Set::Scalar->new(
    "Ext_M",
    "Ext_A",
    "Ext_F",
    "Ext_D",
    "Ext_Zca",
    "Ext_Zcf",
    "Ext_Zcd",
);

1;
