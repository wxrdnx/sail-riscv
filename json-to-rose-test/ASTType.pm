package ASTType;

use strict;
use warnings;
use Exporter 'import';

our @EXPORT_OK = qw(EXP_TYPE_VAR EXP_TYPE_FUNC EXP_TYPE_TUPLE EXP_TYPE_WILD EXP_BLOCK EXP_ASSIGN EXP_MATCH);

use constant {
    NULL => 0x0000,
    EXP_VAR => 0x0001,
    EXP_FUNC => 0x0002,
    EXP_TUPLE => 0x0003,
    EXP_WILD => 0x0004,
    EXP_BLOCK => 0x0100,
    EXP_ASSIGN => 0x0101,
    EXP_MATCH => 0x0102,
};

use constant {
    OP_SIGN_EXTEND => 0,
};

1;
