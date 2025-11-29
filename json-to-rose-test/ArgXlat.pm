package ArgXlat;

use strict;
use warnings;
use Exporter 'import';

our @EXPORT_OK =
  qw(sail_rose_args_map c_insn_new_arg c_insn_new_insn CS_SAIL_IDX CS_SAIL_FIXED);

#
# Map Capstone argument index to rose argument index
#
our %sail_rose_args_map = (
    "UTYPE" => {
        "rd"  => 0,
        "imm" => 1,
    },
    "JAL" => {
        "rd"  => 0,
        "imm" => 1,
    },
    "RISCV_JALR" => {
        "rd"  => 0,
        "rs1" => 1,
        "imm" => 2,
    },
    "BTYPE" => {
        "rs1" => 0,
        "rs2" => 1,
        "imm" => 2,
    },
    "ITYPE" => {
        "rd"  => 0,
        "rs1" => 1,
        "imm" => 2,
    },
    "SHIFTIOP" => {
        "rd"    => 0,
        "rs1"   => 1,
        "shamt" => 2,
    },
    "RTYPE" => {
        "rd"  => 0,
        "rs1" => 1,
        "rs2" => 2,
    },
    "ADDIW" => {
        "rd"  => 0,
        "rs1" => 1,
        "imm" => 2,
    },
    "RTYPEW" => {
        "rd"  => 0,
        "rs1" => 1,
        "rs2" => 2,
    },
    "SHIFTIWOP" => {
        "rd"    => 0,
        "rs1"   => 1,
        "shamt" => 2,
    },
    "LOAD" => {
        "imm"   => 1,
        "rs1"   => 1,
        "rd"    => 0,
    },
    "STORE" => {
        "imm"   => 1,
        "rs2"   => 0,
        "rs1"   => 1,
    },
    "LOADRES" => {
        "rd"  => 0,
        "rs1" => 1,
    },
    "STORECON" => {
        "rd"  => 0,
        "rs1" => 1,
        "rs2" => 2,
    },
    "AMO" => {
        "rd"  => 0,
        "rs2" => 1,
        "rs1" => 2,
    },
    "MUL" => {
        "rd"  => 0,
        "rs1" => 1,
        "rs2" => 2,
    },
    "DIV" => {
        "rd"  => 0,
        "rs1" => 1,
        "rs2" => 2,
    },
    "REM" => {
        "rd"  => 0,
        "rs1" => 1,
        "rs2" => 2,
    },
    "MULW" => {
        "rd"  => 0,
        "rs1" => 1,
        "rs2" => 2,
    },
    "DIVW" => {
        "rd"  => 0,
        "rs1" => 1,
        "rs2" => 2,
    },
    "REMW" => {
        "rd"  => 0,
        "rs1" => 1,
        "rs2" => 2,
    },
);

#
# Capstone C-Extension index <-> Sail C-Extension index
#

use constant {
    CS_SAIL_IDX   => 'index',
    CS_SAIL_FIXED => 'fixed',
    REG_ZERO      => 0,
    REG_RA        => 1,
    REG_SP        => 2,
};

our %c_insn_new_arg = (
    "C_NOP"      => [],
    "C_ADDI4SPN" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 },
        { kind => CS_SAIL_IDX, index => 2 }
    ],
    "C_LW" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_LD" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_SW" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_SD" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_ADDI" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_JAL" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_ADDIW" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_LI" => [
        { kind => CS_SAIL_IDX,   index => 0 },
        { kind => CS_SAIL_FIXED, reg   => REG_ZERO },
        { kind => CS_SAIL_IDX,   index => 1 }
    ],
    "C_ADDI16SP" => [
        { kind => CS_SAIL_FIXED, reg   => REG_SP },
        { kind => CS_SAIL_FIXED, reg   => REG_SP },
        { kind => CS_SAIL_IDX,   index => 1 }
    ],
    "C_LUI" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_SRLI" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_SRAI" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_ANDI" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_SUB" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_XOR" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_OR" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_AND" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_SUBW" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_ADDW" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_J" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_BEQZ" => [
        { kind => CS_SAIL_IDX,   index => 0 },
        { kind => CS_SAIL_FIXED, reg   => REG_ZERO },
        { kind => CS_SAIL_IDX,   index => 1 }
    ],
    "C_BNEZ" => [
        { kind => CS_SAIL_IDX,   index => 0 },
        { kind => CS_SAIL_FIXED, reg   => REG_ZERO },
        { kind => CS_SAIL_IDX,   index => 1 }
    ],
    "C_SLLI" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_LWSP" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_LDSP" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_SWSP" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_SDSP" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
    "C_JR" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 },
        { kind => CS_SAIL_IDX, index => 2 }
    ],    # not [-1, 0, -1] because registers are massaged!
    "C_JALR" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 },
        { kind => CS_SAIL_IDX, index => 2 }
    ],    # not [-2, 0, -1] because registers are massaged!
    "C_MV" => [
        { kind => CS_SAIL_IDX,   index => 0 },
        { kind => CS_SAIL_FIXED, reg   => REG_ZERO },
        { kind => CS_SAIL_IDX,   index => 1 }
    ],
    "C_ADD" => [
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 0 },
        { kind => CS_SAIL_IDX, index => 1 }
    ],
);

#
# cext <-> base instruction index
# -1 means that the instruction is mapped to a single instruction group
#
our %c_insn_new_insn = (
    "C_NOP"      => -1,
    "C_ADDI4SPN" =>  3,
    "C_LW"       => -1,
    "C_LD"       => -1,
    "C_SW"       => -1,
    "C_SD"       => -1,
    "C_ADDI"     =>  3,
    "C_JAL"      => -1,
    "C_ADDIW"    => -1,
    "C_LI"       =>  3,
    "C_ADDI16SP" =>  3,
    "C_LUI"      =>  2,
    "C_SRLI"     =>  3,
    "C_SRAI"     =>  3,
    "C_ANDI"     =>  3,
    "C_SUB"      =>  3,
    "C_XOR"      =>  3,
    "C_OR"       =>  3,
    "C_AND"      =>  3,
    "C_SUBW"     =>  3,
    "C_ADDW"     =>  3,
    "C_J"        => -1,
    "C_BEQZ"     =>  3,
    "C_BNEZ"     =>  3,
    "C_SLLI"     =>  3,
    "C_LWSP"     => -1,
    "C_LDSP"     => -1,
    "C_SWSP"     => -1,
    "C_SDSP"     => -1,
    "C_JR"       => -1,
    "C_JALR"     => -1,
    "C_MV"       =>  3,
    "C_ADD"      =>  3,
);

1;
