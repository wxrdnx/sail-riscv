package ASTType;

use strict;
use warnings;
use Exporter 'import';
our @EXPORT_OK = qw(
    LIT_NULL
    LIT_NUM
    LIT_ID
    LIT_HEX
    LIT_BIN
    EXP_VAR
    EXP_LIT
    EXP_FUNC
    EXP_TUPLE
    EXP_WILD
    EXP_BLOCK
    EXP_FOR
    EXP_ASSIGN
    EXP_MATCH
    EXP_MATCH_OP
    EXP_VEC_INDEX
    EXP_VEC_RANGE
    EXP_APP
    EXP_TERNARY
    EXP_RETURN
    EXP_FIELD
    EXP_CONVERT
    EXP_EXCEPTION
    OP_IDENT
    OP_SIGN_EXTEND
    OP_ZERO_EXTEND
    OP_READ
    OP_READ_REG
    OP_READ_IMM
    OP_WRITE_REG
    OP_NUMBER
    OP_BOOL
    OP_ADD
    OP_SUB
    OP_MUL
    OP_DIV_QUOT
    OP_DIV_REM
    OP_NEG
    OP_IF_THEN_ELSE
    OP_EXTRACT
    OP_SHIFT_LEFT
    OP_SHIFT_RIGHT
    OP_SHIFT_RIGHT_ARITH
    OP_ROTATE_LEFT
    OP_ROTATE_RIGHT
    OP_BITWISE_AND
    OP_BITWISE_OR
    OP_BITWISE_XOR
    OP_BITWISE_NOT
    OP_BOOL_AND
    OP_BOOL_OR
    OP_BOOL_NOT
    OP_TO_BOOL
    OP_IS_EQUAL
    OP_IS_NOT_EQUAL
    OP_IS_SIGNED_LESS_THAN
    OP_IS_SIGNED_GREATER_THAN
    OP_IS_SIGNED_LESS_THAN_EQUAL
    OP_IS_SIGNED_GREATER_THAN_EQUAL
    OP_IS_UNSIGNED_LESS_THAN
    OP_IS_UNSIGNED_GREATER_THAN
    OP_IS_UNSIGNED_LESS_THAN_EQUAL
    OP_IS_UNSIGNED_GREATER_THAN_EQUAL
    OP_IS_ZERO
    OP_CONCAT
    OP_GET_PC
    OP_GET_NEXT_PC
    OP_SET_NEXT_PC
    OP_EXTEND_VALUE
    OP_EFFECTIVE_ADDRESS
    OP_MEM_READ
    OP_MEM_WRITE
    OP_MEM_WRITE_VALUE
    OP_MEM_WRITE_EA
);

use constant {
    LIT_NULL => 'Null',
    LIT_ID => 'Identity',
    LIT_NUM => 'Decimal Number',
    LIT_HEX => 'Hex Number',
    LIT_BIN => 'Binary Number',
};

use constant {
    EXP_VAR => 'Variable',
    EXP_LIT => 'Literal',
    EXP_FUNC => 'Function',
    EXP_TUPLE => 'Tuple',
    EXP_WILD => 'Wildcard',
    EXP_BLOCK => 'Block',
    EXP_FOR => 'For Loop',
    EXP_ASSIGN => 'Assignment',
    EXP_MATCH => 'Match',
    EXP_MATCH_OP => 'Match Operation',
    EXP_VEC_INDEX => 'Vector Index',
    EXP_VEC_RANGE => 'Vector Range',
    EXP_APP => 'Application',
    EXP_TERNARY => 'Ternary',
    EXP_RETURN => 'Return',
    EXP_FIELD => 'Field Access',
    EXP_CONVERT => 'Convert',
    EXP_EXCEPTION => 'Exception',
};

use constant {
    OP_IDENT => 'Identity Function',
    OP_SIGN_EXTEND => 'Sign Extend',
    OP_ZERO_EXTEND => 'Zero Extend',
    OP_READ_REG => 'Read Register',
    OP_READ_IMM => 'Read Immediate',
    OP_WRITE_REG => 'Write Register',
    OP_NUMBER => 'To Number',
    OP_BOOL => 'To Boolean',
    OP_ADD => 'Add',
    OP_SUB => 'Subtract',
    OP_MUL => 'Multiply',
    OP_DIV_QUOT => 'Divide',
    OP_DIV_REM => 'Modulo',
    OP_NEG => 'Negate',
    OP_IF_THEN_ELSE => 'If Then Else',
    OP_EXTRACT => 'Extract Bits',
    OP_SHIFT_LEFT => 'Shift Left',
    OP_SHIFT_RIGHT => 'Shift Right',
    OP_SHIFT_RIGHT_ARITH => 'Shift Right Arithmetic',
    OP_ROTATE_LEFT => 'Rotate Left',
    OP_ROTATE_RIGHT => 'Rotate Right',
    OP_BITWISE_AND => 'Bitwise And',
    OP_BITWISE_OR => 'Bitwise Or',
    OP_BITWISE_XOR => 'Bitwise Xor',
    OP_BITWISE_NOT => 'Bitwise Not',
    OP_BOOL_AND => 'Boolean And',
    OP_BOOL_OR => 'Boolean Or',
    OP_BOOL_NOT => 'Boolean Not',
    OP_TO_BOOL => 'To Boolean',
    OP_IS_EQUAL => 'Is Equal',
    OP_IS_NOT_EQUAL => 'Is Not Equal',
    OP_IS_SIGNED_LESS_THAN => 'Is Signed Less Than',
    OP_IS_SIGNED_GREATER_THAN => 'Is Signed Greater Than',
    OP_IS_SIGNED_LESS_THAN_EQUAL => 'Is Signed Less Than Equal',
    OP_IS_SIGNED_GREATER_THAN_EQUAL => 'Is Signed Greater Than Equal',
    OP_IS_UNSIGNED_LESS_THAN => 'Is Unsigned Less Than',
    OP_IS_UNSIGNED_GREATER_THAN => 'Is Unsigned Greater Than',
    OP_IS_UNSIGNED_LESS_THAN_EQUAL => 'Is Unsigned Less Than Equal',
    OP_IS_UNSIGNED_GREATER_THAN_EQUAL => 'Is Unsigned Greater Than Equal',
    OP_IS_ZERO => 'Is Zero',
    OP_CONCAT => 'Concatenate',
    OP_GET_PC => 'Get Program Counter',
    OP_GET_NEXT_PC => 'Get Next Program Counter',
    OP_SET_NEXT_PC => 'Set Next Program Counter',
    OP_EXTEND_VALUE => 'Extend Value',
    OP_EFFECTIVE_ADDRESS => 'Get Effective Address',
    OP_MEM_READ => 'Read Memory',
    OP_MEM_WRITE => 'Write Memory',
    OP_MEM_WRITE_VALUE => 'Write Memory Value',
    OP_MEM_WRITE_EA => 'Write Memory Effective Address',
};

1;
