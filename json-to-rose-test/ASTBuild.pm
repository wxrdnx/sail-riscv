package ASTBuild;

use strict;
use warnings;
use Exporter 'import';

use lib "$FindBin::Bin";
use ASTNode;
use ASTType;
use ParserConst;

use Data::Dumper;

use ASTType qw(
    LIT_NULL
    LIT_NUM
    LIT_ID
    LIT_HEX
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

use ParserConst qw(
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

sub parse_ast {
    my ($self, $ast, $curr_set) = @_;
    return $self->do_exp($ast, $curr_set);
}

sub do_pat {
    my ($self, $ast, $curr_set) = @_;
    if (exists $ast->{P_typ}) {
        # Ignore type annotation
        my ($p_type, $p_id) = @{$ast->{P_typ}};
        my $id = $p_id->{P_id}->[0]->{Id};
        if (exists $p_type->{Typ_tuple}) {
            # Ignore type and grab the tuple variable
            my @ids = map {$self->do_pat($_, $curr_set)} @{$p_id->{P_tuple}->[0]};
            return ASTNode->new_tuple_node(\@ids);
        }
        my $id_node = ASTNode->new_var_node($id);
        return $id_node;
    }
    elsif (exists $ast->{P_id}) {
        my $p_id = $ast->{P_id}->[0]->{Id};
        return ASTNode->new_var_node($p_id);
    }
    elsif (exists $ast->{P_var}) {
        my $p_id = $ast->{P_var}->[0]->{P_id}->[0]->{Id};
        return ASTNode->new_var_node($p_id);
    }
    elsif (exists $ast->{P_app}) {
        my $app = $ast->{P_app};
        my $id = $app->[0]->{Id};
        my @args = map {$self->do_pat($_, $curr_set)} @{$app->[1]};
        return ASTNode->new_app_node($id, \@args);
    }
    elsif (exists $ast->{P_tuple}) {
        my $tuple = $ast->{P_tuple}->[0];
        my @tuple_elem = map {$self->do_pat($_, $curr_set)} @$tuple;
        return ASTNode->new_tuple_node(\@tuple_elem);
    }
    elsif (exists $ast->{P_wild}) {
        return ASTNode->new_wild_node();
    }
    elsif (exists $ast->{P_lit}) {
        return ASTNode->new_lit_node($ast->{P_lit}->[0]);
    }
}

sub do_pexp {
    my ($self, $ast, $curr_set) = @_;
    if (exists $ast->{Pat_exp}) {
        my ($key_ast, $val_ast) = @{$ast->{Pat_exp}};
        return [$self->do_pat($key_ast, $curr_set), $self->do_exp($val_ast, $curr_set)];
    }
}

sub do_letbind {
    my ($self, $ast, $curr_set) = @_;
    my ($pat_ast, $exp_ast) = @{$ast->{LB_val}};

    # Ignore redundant assignments in C-extensions
    if ($curr_set =~ /^C_.*$/) {
        return ASTNode->new_null_node();
    }
    # Ignore type-level variable binding
    if (exists $pat_ast->{P_var}->[1]->{TP_var}) {
        return ASTNode->new_null_node();
    }

    my $id = $self->do_pat($pat_ast, $curr_set);
    my $exp = $self->do_exp($exp_ast, $curr_set);
    if ($id->is_null_node() || $exp->is_null_node()) {
        return ASTNode->new_null_node();
    }
    return ASTNode->new_assign_node($id, $exp);
}

sub do_lexp {
    my ($self, $ast, $curr_set) = @_;
    if (exists $ast->{LE_id}) {
        return ASTNode->new_id_node($ast->{LE_id}->[0]->{Id});
    }
    elsif (exists $ast->{LE_typ}) {
        # ignore type information
        return ASTNode->new_id_node($ast->{LE_typ}->[1]->{Id});
    }
    elsif (exists $ast->{LE_vector}) {
        my ($vec_ast, $index_ast) = @{$ast->{LE_vector_range}};
        my $vec_node = $self->do_lexp($vec_ast, $curr_set);
        my $index_node = $self->do_exp($index_ast, $curr_set);
        return ASTNode->new_vec_index_node($vec_node, $index_node);
    }
    elsif (exists $ast->{LE_vector_range}) {
        my ($vec_ast, $range_start_ast, $range_end_ast) = @{$ast->{LE_vector_range}};
        my $vec_node = $self->do_lexp($vec_ast, $curr_set);
        my $range_start_node = $self->do_exp($range_start_ast, $curr_set);
        my $range_end_node = $self->do_exp($range_end_ast, $curr_set);
        return ASTNode->new_vec_range_node($vec_node, $range_start_node, $range_end_node);
    }
    return ASTNode->new_null_node();
}

sub do_varbind {
    my ($self, $var_ast, $bind_ast, $curr_set) = @_;
    my $var_node = $self->do_lexp($var_ast, $curr_set);
    my $bind_node = $self->do_exp($bind_ast, $curr_set);
    return ASTNode->new_assign_node($var_node, $bind_node);
}

sub do_exp {
    my ($self, $ast, $curr_set) = @_;
    if (exists $ast->{E_block}) {
        my ($exps_ast) = @{$ast->{E_block}};
        my @asts = map { $self->do_exp($_, $curr_set); } @$exps_ast;
        @asts = grep { !$_->is_null_node() } @asts;
        return ASTNode->new_block_node(\@asts);
    }
    elsif (exists $ast->{E_let}) {
        my ($letbind_ast, $exp_ast) = @{$ast->{E_let}};
        my $let_node = $self->do_letbind($letbind_ast, $curr_set);
        my $next_node = $self->do_exp($exp_ast, $curr_set);
        if ($let_node->is_null_node()) {
            return $next_node;
        }
        if ($next_node->is_null_node()) {
            return $let_node;
        }
        $let_node->append_sibling($next_node);
        return $let_node;
    }
    elsif (exists $ast->{E_var}) {
        my ($var_ast, $bind_ast, $exp_ast) = @{$ast->{E_var}};
        my $let_node = $self->do_varbind($var_ast, $bind_ast, $curr_set);
        my $next_node = $self->do_exp($exp_ast, $curr_set);
        if ($let_node->is_null_node()) {
            return $next_node;
        }
        if ($next_node->is_null_node()) {
            return $let_node;
        }
        $let_node->append_sibling($next_node);
        return $let_node;
    }
    elsif (exists $ast->{E_for}) {
        my ($i_ast, $init_val_ast, $fini_val_ast, $step_val_ast, $ord, $block_ast) = @{$ast->{E_for}};
        my $i = ASTNode->new_id_node($i_ast->{Id});
        my $init_val_node = $self->do_exp($init_val_ast, $curr_set);
        my $fini_val_node = $self->do_exp($fini_val_ast, $curr_set);
        my $step_val_node = $self->do_exp($step_val_ast, $curr_set);
        my $block_node = $self->do_exp($block_ast, $curr_set);
        my $for_node = ASTNode->new_for_node($i, $init_val_node, $fini_val_node, $step_val_node, $ord, $block_node);
        return $for_node;
    }
    elsif (exists $ast->{E_app}) {
        my ($id_ast, $exps_ast) = @{$ast->{E_app}};
        if (exists $id_ast->{Id}) {
            my $function_name = $id_ast->{Id};
            if ($function_name eq "execute" && $curr_set =~ /^C_.*$/) {
                my ($exp) = @{$exps_ast};
                my $conv_type = $exp->{E_app}->[0]->{Id};
                my $conv_insn_index = $ArgXlat::c_insn_new_insn{$curr_set};
                my $conv_args_tuple = $exp->{E_app}->[1]->[0]->{E_tuple};
                my $conv_insn = $conv_insn_index != -1
                ? $conv_args_tuple->[0]->[$conv_insn_index]->{E_id}->[0]->{Id}
                : $conv_type;
                $conv_insn = $conv_insn =~ /^RISCV_(.*)$/ ? $1 : $conv_insn;
                $conv_insn = lc($conv_insn) =~ tr/./_/r;
                my $exec_node = ASTNode->new_convert_node($conv_insn, $conv_type);
                if ($conv_insn =~ /^LOAD$/) {
                    my $is_unsigned = ($conv_args_tuple->[0]->[3]->{E_lit}->[0]) eq "L_true";
                    my $width_bytes = $conv_args_tuple->[0]->[4]->{E_lit}->[0]->{L_num};
                    $exec_node->append_attribute(IS_UNSIGNED_VAR, $is_unsigned);
                    $exec_node->append_attribute(WIDTH_BYTES_VAR, $width_bytes);
                }
                return $exec_node;
            }
            # Identity function, do nothing
            if ($function_name eq "__id") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);
                return $exp_node;
            }
            elsif ($function_name eq "sign_extend") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_SIGN_EXTEND, [$exp2_node, $exp1_node]);
            }
            # Arithmetics, boolean logic operators, comparison operators, and sign/zero extensions
            elsif ($function_name eq "zero_extend") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_ZERO_EXTEND, [$exp2_node, $exp1_node]);
            }
            elsif ($function_name eq "extend_value") {
                my ($is_unsigned_ast, $result_ast) = @{$exps_ast};
                my $result_node = $self->do_exp($result_ast);
                return ASTNode->new_func_node(OP_EXTEND_VALUE, [$result_node]);
            }
            elsif ($function_name eq "subrange_bits") {
                my ($value_ast, $high_bit_ast, $low_bit_ast) = @{$exps_ast};
                my $value_node = $self->do_exp($value_ast, $curr_set);
                my $high_bit_node = $self->do_exp($high_bit_ast, $curr_set);
                my $low_bit_node = $self->do_exp($low_bit_ast, $curr_set);
                return ASTNode->new_func_node(OP_EXTRACT, [$value_node, $low_bit_node, $high_bit_node]);
            }
            elsif ($function_name eq "negate_atom") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);
                return ASTNode->new_func_node(OP_NEG, [$exp_node]);
            }
            elsif ($function_name =~ /^add_(bits|vec|atom)$/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_ADD, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name =~ /^sub_(bits|vec|atom)$/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_SUB, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "mult_atom") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_MUL, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name =~ /^quot(_positive)?_round_zero$/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_DIV_QUOT, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name =~ /^rem(_positive)?_round_zero$/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_DIV_REM, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "shift_bits_left") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_SHIFT_LEFT, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "shift_bits_right") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_SHIFT_RIGHT, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "shift_bits_right_arith" || $function_name =~ /shift_right_arith(32|64)/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_SHIFT_RIGHT_ARITH, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "rotate_bits_left") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_ROTATE_LEFT, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "rotate_bits_right") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_ROTATE_RIGHT, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "and_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(OP_BITWISE_AND, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "or_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(OP_BITWISE_OR, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "xor_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(OP_BITWISE_XOR, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "not_vec") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);

                return ASTNode->new_func_node(OP_BITWISE_NOT, [$exp_node]);
            }
            elsif ($function_name eq "and_bool") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(OP_BOOL_AND, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "or_bool") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(OP_BOOL_OR, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name =~ /^not(|_bool)$/) {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);

                return ASTNode->new_func_node(OP_BOOL_NOT, [$exp_node]);
            }
            elsif ($function_name eq "bool_to_bits") {
                # In C++ ROSE, bool is the same as int, so do nothing
                my ($exp_ast) = @{$exps_ast};
                return $self->do_exp($exp_ast, $curr_set);
            }
            elsif ($function_name eq "bool_bits_forwards") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);
                my $impl_node1 = ASTNode->new_num_node(1);
                my $impl_node2 = ASTNode->new_num_node(0);

                return ASTNode->new_func_node(OP_TO_BOOL, [$exp_node, $impl_node1, $impl_node2]);
            }
            elsif ($function_name eq "zeros") {
                return ASTNode->new_number_node(0);
            }
            elsif ($function_name eq "rev8") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);
                my $temp_node = ASTNode->new_id_node(TEMP_VAR);
                my $assign_node = ASTNode->new_assign_node($temp_node, $exp_node);
                my @part_nodes = map {
                    ASTNode->new_func_node(OP_EXTRACT, [$temp_node, ASTNode->new_num_node($_), ASTNode->new_num_node($_ + 8)]);
                } grep { $_ % 8 == 0 } 0.. XLENBITS - 1;
                my $add_node = $part_nodes[0];
                for my $i (1 .. $#part_nodes) {
                    $add_node = ASTNode->new_func_node(
                        OP_CONCAT,
                        [ $part_nodes[$i], $add_node ]
                    );
                }
                $assign_node->append_sibling($add_node);
                return $assign_node;
            }
            elsif ($function_name eq "count_ones") {
                # SWAR method
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);

                my $temp_node = ASTNode->new_id_node(TEMP_VAR);
                my $temp_assign_node = ASTNode->new_assign_node($temp_node, $exp_node);
                # x = x - ((x >> 1) & 0x5555555555555555ULL);
                my $shift_right_node1 = ASTNode->new_func_node(OP_SHIFT_RIGHT, [$temp_node, ASTNode->new_number_node(1)]);
                my $shift_and_node1 = ASTNode->new_func_node(OP_BITWISE_AND, [$shift_right_node1, ASTNode->new_hex_node("5555555555555555")]);
                my $sub_node1 = ASTNode->new_func_node(OP_SUB, [$temp_node, $shift_and_node1]);
                my $assign_node1 = ASTNode->new_assign_node($temp_node, $sub_node1);
                # x = (x & 0x3333333333333333ULL) + ((x >> 2) & 0x3333333333333333ULL);
                my $and_node2 = ASTNode->new_func_node(OP_BITWISE_AND, [$temp_node, ASTNode->new_hex_node("3333333333333333")]);
                my $shift_right_node2 = ASTNode->new_func_node(OP_SHIFT_RIGHT, [$temp_node, ASTNode->new_number_node(2)]);
                my $shift_and_node2 = ASTNode->new_func_node(OP_BITWISE_AND, [$and_node2, ASTNode->new_hex_node("3333333333333333")]);
                my $add_node2 = ASTNode->new_func_node(OP_ADD, [$and_node2, $shift_and_node2]);
                my $assign_node2 = ASTNode->new_assign_node($temp_node, $add_node2);
                # x = (x + (x >> 4)) & 0x0F0F0F0F0F0F0F0FULL;
                my $shift_right_node3 = ASTNode->new_func_node(OP_SHIFT_RIGHT, [$temp_node, ASTNode->new_number_node(4)]);
                my $add_node3 = ASTNode->new_func_node(OP_ADD, [$temp_node, $shift_right_node3]);
                my $and_node3 = ASTNode->new_func_node(OP_BITWISE_AND, [$add_node3, ASTNode->new_hex_node("0F0F0F0F0F0F0F0F")]);
                my $assign_node3 = ASTNode->new_assign_node($temp_node, $and_node3);
                # return (x * 0x0101010101010101ULL) >> 56
                my $mul_node4 = ASTNode->new_func_node(OP_MUL, [$temp_node, ASTNode->new_hex_node("0101010101010101")]);
                my $shift_right_node4 = ASTNode->new_func_node(OP_SHIFT_RIGHT, [$mul_node4, ASTNode->new_number_node(56)]);

                $temp_assign_node->append_sibling($assign_node1);
                $assign_node1->append_sibling($assign_node2);
                $assign_node2->append_sibling($assign_node3);
                $assign_node3->append_sibling($shift_right_node4);
                return $temp_assign_node;
            }
            elsif ($function_name eq "count_leading_zeros") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);

                my $tmp_node = ASTNode->new_id_node(TEMP_VAR);
                my $x_node = ASTNode->new_id_node(TEMP_VAR . "_x");
                my $n_node = ASTNode->new_id_node(TEMP_VAR . "_n");

                my $tmp_assign_node = ASTNode->new_assign_node($tmp_node, $exp_node);
                my $x_init_node = ASTNode->new_assign_node($x_node, $tmp_node);
                my $n_init_node = ASTNode->new_assign_node($n_node, ASTNode->new_number_node(0));
                # int clz64(uint64_t x) {
                #     if (x == 0) return 64;
                #     int n = 0;
                #     if ((x & 0xFFFFFFFF00000000ULL) == 0) { n += 32; x <<= 32; }
                #     if ((x & 0xFFFF000000000000ULL) == 0) { n += 16; x <<= 16; }
                #     if ((x & 0xFF00000000000000ULL) == 0) { n += 8;  x <<= 8;  }
                #     if ((x & 0xF000000000000000ULL) == 0) { n += 4;  x <<= 4;  }
                #     if ((x & 0xC000000000000000ULL) == 0) { n += 2;  x <<= 2;  }
                #     if ((x & 0x8000000000000000ULL) == 0) { n += 1;           }
                #     return n;
                # }
                my $and_node1 = ASTNode->new_func_node(OP_BITWISE_AND, [$x_node, ASTNode->new_hex_node("FFFFFFFF00000000")]);
                my $is_zero_node1 = ASTNode->new_func_node(OP_IS_ZERO, [$and_node1]);
                my $n_assign_exp_node1 = ASTNode->new_ite_node($is_zero_node1, ASTNode->new_func_node(OP_ADD, [$n_node, ASTNode->new_number_node(32)]), $n_node);
                my $x_assign_exp_node1 = ASTNode->new_ite_node($is_zero_node1, ASTNode->new_func_node(OP_SHIFT_LEFT, [$x_node, ASTNode->new_number_node(32)]), $x_node);
                my $n_assign_node1 = ASTNode->new_assign_node($n_node, $n_assign_exp_node1);
                my $x_assign_node1 = ASTNode->new_assign_node($x_node, $x_assign_exp_node1);

                my $and_node2 = ASTNode->new_func_node(OP_BITWISE_AND, [$x_node, ASTNode->new_hex_node("FFFF000000000000")]);
                my $is_zero_node2 = ASTNode->new_func_node(OP_IS_ZERO, [$and_node2]);
                my $n_assign_exp_node2 = ASTNode->new_ite_node($is_zero_node2, ASTNode->new_func_node(OP_ADD, [$n_node, ASTNode->new_number_node(16)]), $n_node);
                my $x_assign_exp_node2 = ASTNode->new_ite_node($is_zero_node2, ASTNode->new_func_node(OP_SHIFT_LEFT, [$x_node, ASTNode->new_number_node(16)]), $x_node);
                my $n_assign_node2 = ASTNode->new_assign_node($n_node, $n_assign_exp_node2);
                my $x_assign_node2 = ASTNode->new_assign_node($x_node, $x_assign_exp_node2);

                my $and_node3 = ASTNode->new_func_node(OP_BITWISE_AND, [$x_node, ASTNode->new_hex_node("FF00000000000000")]);
                my $is_zero_node3 = ASTNode->new_func_node(OP_IS_ZERO, [$and_node3]);
                my $n_assign_exp_node3 = ASTNode->new_ite_node($is_zero_node3, ASTNode->new_func_node(OP_ADD, [$n_node, ASTNode->new_number_node(8)]), $n_node);
                my $x_assign_exp_node3 = ASTNode->new_ite_node($is_zero_node3, ASTNode->new_func_node(OP_SHIFT_LEFT, [$x_node, ASTNode->new_number_node(8)]), $x_node);
                my $n_assign_node3 = ASTNode->new_assign_node($n_node, $n_assign_exp_node3);
                my $x_assign_node3 = ASTNode->new_assign_node($x_node, $x_assign_exp_node3);

                my $and_node4 = ASTNode->new_func_node(OP_BITWISE_AND, [$x_node, ASTNode->new_hex_node("F000000000000000")]);
                my $is_zero_node4 = ASTNode->new_func_node(OP_IS_ZERO, [$and_node4]);
                my $n_assign_exp_node4 = ASTNode->new_ite_node($is_zero_node4, ASTNode->new_func_node(OP_ADD, [$n_node, ASTNode->new_number_node(4)]), $n_node);
                my $x_assign_exp_node4 = ASTNode->new_ite_node($is_zero_node4, ASTNode->new_func_node(OP_SHIFT_LEFT, [$x_node, ASTNode->new_number_node(4)]), $x_node);
                my $n_assign_node4 = ASTNode->new_assign_node($n_node, $n_assign_exp_node4);
                my $x_assign_node4 = ASTNode->new_assign_node($x_node, $x_assign_exp_node4);

                my $and_node5 = ASTNode->new_func_node(OP_BITWISE_AND, [$x_node, ASTNode->new_hex_node("C000000000000000")]);
                my $is_zero_node5 = ASTNode->new_func_node(OP_IS_ZERO, [$and_node5]);
                my $n_assign_exp_node5 = ASTNode->new_ite_node($is_zero_node5, ASTNode->new_func_node(OP_ADD, [$n_node, ASTNode->new_number_node(2)]), $n_node);
                my $x_assign_exp_node5 = ASTNode->new_ite_node($is_zero_node5, ASTNode->new_func_node(OP_SHIFT_LEFT, [$x_node, ASTNode->new_number_node(2)]), $x_node);
                my $n_assign_node5 = ASTNode->new_assign_node($n_node, $n_assign_exp_node5);
                my $x_assign_node5 = ASTNode->new_assign_node($x_node, $x_assign_exp_node5);

                my $and_node6 = ASTNode->new_func_node(OP_BITWISE_AND, [$x_node, ASTNode->new_hex_node("8000000000000000")]);
                my $is_zero_node6 = ASTNode->new_func_node(OP_IS_ZERO, [$and_node6]);
                my $n_assign_exp_node6 = ASTNode->new_ite_node($is_zero_node6, ASTNode->new_func_node(OP_ADD, [$n_node, ASTNode->new_number_node(1)]), $n_node);
                my $n_assign_node6 = ASTNode->new_assign_node($n_node, $n_assign_exp_node6);

                my $check_zero_ite_node = ASTNode->new_func_node(OP_IS_ZERO, [$x_node]);
                my $result_node = ASTNode->new_ite_node($check_zero_ite_node, ASTNode->new_number_node(XLENBITS), $tmp_node);

                $tmp_assign_node->append_sibling($x_init_node);
                $x_init_node->append_sibling($n_init_node);
                $n_init_node->append_sibling($n_assign_node1);
                $n_assign_node1->append_sibling($x_assign_node1);
                $x_assign_node1->append_sibling($n_assign_node2);
                $n_assign_node2->append_sibling($x_assign_node2);
                $x_assign_node2->append_sibling($n_assign_node3);
                $n_assign_node3->append_sibling($x_assign_node3);
                $x_assign_node3->append_sibling($n_assign_node5);
                $n_assign_node4->append_sibling($x_assign_node4);
                $x_assign_node4->append_sibling($n_assign_node4);
                $n_assign_node5->append_sibling($x_assign_node5);
                $x_assign_node5->append_sibling($n_assign_node6);
                $n_assign_node6->append_sibling($result_node);

                return $tmp_assign_node;
            }
            elsif ($function_name eq "count_trailing_zeros") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);

                my $tmp_node = ASTNode->new_id_node(TEMP_VAR);
                my $x_node = ASTNode->new_id_node(TEMP_VAR . "_x");
                my $n_node = ASTNode->new_id_node(TEMP_VAR . "_n");

                my $tmp_assign_node = ASTNode->new_assign_node($tmp_node, $exp_node);
                my $x_init_node = ASTNode->new_assign_node($x_node, $tmp_node);
                my $n_init_node = ASTNode->new_assign_node($n_node, ASTNode->new_number_node(0));
                # int clz64(uint64_t x) {
                #     if (x == 0) return 64;
                #     int n = 0;
                #     if ((x & 0xFFFFFFFF) == 0) { n += 32; x <<= 32; }
                #     if ((x & 0x0000FFFF) == 0) { n += 16; x <<= 16; }
                #     if ((x & 0x000000FF) == 0) { n += 8;  x <<= 8;  }
                #     if ((x & 0x0000000F) == 0) { n += 4;  x <<= 4;  }
                #     if ((x & 0x00000003) == 0) { n += 2;  x <<= 2;  }
                #     if ((x & 0x00000001) == 0) { n += 1;           }
                #     return n;
                # }
                my $and_node1 = ASTNode->new_func_node(OP_BITWISE_AND, [$x_node, ASTNode->new_hex_node("00000000FFFFFFFF")]);
                my $is_zero_node1 = ASTNode->new_func_node(OP_IS_ZERO, [$and_node1]);
                my $n_assign_exp_node1 = ASTNode->new_ite_node($is_zero_node1, ASTNode->new_func_node(OP_ADD, [$n_node, ASTNode->new_number_node(32)]), $n_node);
                my $x_assign_exp_node1 = ASTNode->new_ite_node($is_zero_node1, ASTNode->new_func_node(OP_SHIFT_LEFT, [$x_node, ASTNode->new_number_node(32)]), $x_node);
                my $n_assign_node1 = ASTNode->new_assign_node($n_node, $n_assign_exp_node1);
                my $x_assign_node1 = ASTNode->new_assign_node($x_node, $x_assign_exp_node1);

                my $and_node2 = ASTNode->new_func_node(OP_BITWISE_AND, [$x_node, ASTNode->new_hex_node("000000000000FFFF")]);
                my $is_zero_node2 = ASTNode->new_func_node(OP_IS_ZERO, [$and_node2]);
                my $n_assign_exp_node2 = ASTNode->new_ite_node($is_zero_node2, ASTNode->new_func_node(OP_ADD, [$n_node, ASTNode->new_number_node(16)]), $n_node);
                my $x_assign_exp_node2 = ASTNode->new_ite_node($is_zero_node2, ASTNode->new_func_node(OP_SHIFT_LEFT, [$x_node, ASTNode->new_number_node(16)]), $x_node);
                my $n_assign_node2 = ASTNode->new_assign_node($n_node, $n_assign_exp_node2);
                my $x_assign_node2 = ASTNode->new_assign_node($x_node, $x_assign_exp_node2);

                my $and_node3 = ASTNode->new_func_node(OP_BITWISE_AND, [$x_node, ASTNode->new_hex_node("00000000000000FF")]);
                my $is_zero_node3 = ASTNode->new_func_node(OP_IS_ZERO, [$and_node3]);
                my $n_assign_exp_node3 = ASTNode->new_ite_node($is_zero_node3, ASTNode->new_func_node(OP_ADD, [$n_node, ASTNode->new_number_node(8)]), $n_node);
                my $x_assign_exp_node3 = ASTNode->new_ite_node($is_zero_node3, ASTNode->new_func_node(OP_SHIFT_LEFT, [$x_node, ASTNode->new_number_node(8)]), $x_node);
                my $n_assign_node3 = ASTNode->new_assign_node($n_node, $n_assign_exp_node3);
                my $x_assign_node3 = ASTNode->new_assign_node($x_node, $x_assign_exp_node3);

                my $and_node4 = ASTNode->new_func_node(OP_BITWISE_AND, [$x_node, ASTNode->new_hex_node("000000000000000F")]);
                my $is_zero_node4 = ASTNode->new_func_node(OP_IS_ZERO, [$and_node4]);
                my $n_assign_exp_node4 = ASTNode->new_ite_node($is_zero_node4, ASTNode->new_func_node(OP_ADD, [$n_node, ASTNode->new_number_node(4)]), $n_node);
                my $x_assign_exp_node4 = ASTNode->new_ite_node($is_zero_node4, ASTNode->new_func_node(OP_SHIFT_LEFT, [$x_node, ASTNode->new_number_node(4)]), $x_node);
                my $n_assign_node4 = ASTNode->new_assign_node($n_node, $n_assign_exp_node4);
                my $x_assign_node4 = ASTNode->new_assign_node($x_node, $x_assign_exp_node4);

                my $and_node5 = ASTNode->new_func_node(OP_BITWISE_AND, [$x_node, ASTNode->new_hex_node("0000000000000003")]);
                my $is_zero_node5 = ASTNode->new_func_node(OP_IS_ZERO, [$and_node5]);
                my $n_assign_exp_node5 = ASTNode->new_ite_node($is_zero_node5, ASTNode->new_func_node(OP_ADD, [$n_node, ASTNode->new_number_node(2)]), $n_node);
                my $x_assign_exp_node5 = ASTNode->new_ite_node($is_zero_node5, ASTNode->new_func_node(OP_SHIFT_LEFT, [$x_node, ASTNode->new_number_node(2)]), $x_node);
                my $n_assign_node5 = ASTNode->new_assign_node($n_node, $n_assign_exp_node5);
                my $x_assign_node5 = ASTNode->new_assign_node($x_node, $x_assign_exp_node5);

                my $and_node6 = ASTNode->new_func_node(OP_BITWISE_AND, [$x_node, ASTNode->new_hex_node("0000000000000001")]);
                my $is_zero_node6 = ASTNode->new_func_node(OP_IS_ZERO, [$and_node6]);
                my $n_assign_exp_node6 = ASTNode->new_ite_node($is_zero_node6, ASTNode->new_func_node(OP_ADD, [$n_node, ASTNode->new_number_node(1)]), $n_node);
                my $n_assign_node6 = ASTNode->new_assign_node($n_node, $n_assign_exp_node6);

                my $check_zero_ite_node = ASTNode->new_func_node(OP_IS_ZERO, [$x_node]);
                my $result_node = ASTNode->new_ite_node($check_zero_ite_node, ASTNode->new_number_node(XLENBITS), $n_node);

                $tmp_assign_node->append_sibling($x_init_node);
                $x_init_node->append_sibling($n_init_node);
                $n_init_node->append_sibling($n_assign_node1);
                $n_assign_node1->append_sibling($x_assign_node1);
                $x_assign_node1->append_sibling($n_assign_node2);
                $n_assign_node2->append_sibling($x_assign_node2);
                $x_assign_node2->append_sibling($n_assign_node3);
                $n_assign_node3->append_sibling($x_assign_node3);
                $x_assign_node3->append_sibling($n_assign_node5);
                $n_assign_node4->append_sibling($x_assign_node4);
                $x_assign_node4->append_sibling($n_assign_node4);
                $n_assign_node5->append_sibling($x_assign_node5);
                $x_assign_node5->append_sibling($n_assign_node6);
                $n_assign_node6->append_sibling($result_node);

                return $tmp_assign_node;
            }
            elsif ($function_name eq "carryless_mul") {
                # uint64_t m1 = (0x5555555555555555ULL & b);
                # uint64_t m2 = (0xAAAAAAAAAAAAAAAAULL & b) >> 1;
                # uint64_t p1 = (m1 * a);
                # uint64_t p2 = (m2 * a) << 1;
                # uint64_t m4 = (0x3333333333333333ULL & b) >> 2;
                # uint64_t m8 = (0x0F0F0F0F0F0F0F0FULL & b) >> 4;
                # uint64_t m16 = (0x00FF00FF00FF00FFULL & b) >> 8;
                # uint64_t m32 = (0x0000FFFF0000FFFFULL & b) >> 16;
                # uint64_t p4  = (m4  * a) << 2;
                # uint64_t p8  = (m8  * a) << 4;
                # uint64_t p16 = (m16 * a) << 8;
                # uint64_t p32 = (m32 * a) << 16;
                # return p1 ^ p2 ^ p4 ^ p8 ^ p16 ^ p32;

                my $a_node = ASTNode->new_id_node(TEMP_VAR . "_a");
                my $b_node = ASTNode->new_id_node(TEMP_VAR . "_b");
                my $p1_node = ASTNode->new_id_node(TEMP_VAR . "_p1");
                my $p2_node = ASTNode->new_id_node(TEMP_VAR . "_p2");
                my $p4_node = ASTNode->new_id_node(TEMP_VAR . "_p4");
                my $p8_node = ASTNode->new_id_node(TEMP_VAR . "_p8");
                my $p16_node = ASTNode->new_id_node(TEMP_VAR . "_p16");
                my $p32_node = ASTNode->new_id_node(TEMP_VAR . "_p32");

                my $m1_node = ASTNode->new_func_node(OP_BITWISE_AND, [ASTNode->new_hex_node("5555555555555555"), $b_node]);
                my $m2_node = ASTNode->new_func_node(OP_SHIFT_RIGHT, [ASTNode->new_func_node(OP_BITWISE_AND, [ASTNode->new_hex_node("AAAAAAAAAAAAAAAA"), $b_node]), ASTNode->new_number_node(1)]);
                my $m4_node = ASTNode->new_func_node(OP_SHIFT_RIGHT, [ASTNode->new_func_node(OP_BITWISE_AND, [ASTNode->new_hex_node("3333333333333333"), $b_node]), ASTNode->new_number_node(2)]);
                my $m8_node = ASTNode->new_func_node(OP_SHIFT_RIGHT, [ASTNode->new_func_node(OP_BITWISE_AND, [ASTNode->new_hex_node("0F0F0F0F0F0F0F0F"), $b_node]), ASTNode->new_number_node(4)]);
                my $m16_node = ASTNode->new_func_node(OP_SHIFT_RIGHT, [ASTNode->new_func_node(OP_BITWISE_AND, [ASTNode->new_hex_node("00FF00FF00FF00FF"), $b_node]), ASTNode->new_number_node(8)]);
                my $m32_node = ASTNode->new_func_node(OP_SHIFT_RIGHT, [ASTNode->new_func_node(OP_BITWISE_AND, [ASTNode->new_hex_node("0000FFFF0000FFFF"), $b_node]), ASTNode->new_number_node(16)]);
                my $p1_assign_node = ASTNode->new_assign_node($p1_node, ASTNode->new_func_node(OP_MUL, [$m1_node, $a_node]));
                my $p2_assign_node = ASTNode->new_assign_node($p2_node, ASTNode->new_func_node(OP_SHIFT_LEFT, [ASTNode->new_func_node(OP_MUL, [$m2_node, $a_node]), ASTNode->new_number_node(1)]));
                my $p4_assign_node = ASTNode->new_assign_node($p4_node, ASTNode->new_func_node(OP_SHIFT_LEFT, [ASTNode->new_func_node(OP_MUL, [$m4_node, $a_node]), ASTNode->new_number_node(2)]));
                my $p8_assign_node = ASTNode->new_assign_node($p8_node, ASTNode->new_func_node(OP_SHIFT_LEFT, [ASTNode->new_func_node(OP_MUL, [$m8_node, $a_node]), ASTNode->new_number_node(4)]));
                my $p16_assign_node = ASTNode->new_assign_node($p16_node, ASTNode->new_func_node(OP_SHIFT_LEFT, [ASTNode->new_func_node(OP_MUL, [$m16_node, $a_node]), ASTNode->new_number_node(8)]));
                my $p32_assign_node = ASTNode->new_assign_node($p32_node, ASTNode->new_func_node(OP_SHIFT_LEFT, [ASTNode->new_func_node(OP_MUL, [$m32_node, $a_node]), ASTNode->new_number_node(16)]));
                my $result = ASTNode->new_func_node(OP_BITWISE_XOR, [$p1_node, ASTNode->new_func_node(OP_BITWISE_XOR, [$p2_node, ASTNode->new_func_node(OP_BITWISE_XOR, [$p4_node, ASTNode->new_func_node(OP_BITWISE_XOR, [$p8_node, ASTNode->new_func_node(OP_BITWISE_XOR, [$p16_node, $p32_node])])])])]);
                $p1_assign_node->append_sibling($p2_assign_node);
                $p2_assign_node->append_sibling($p4_assign_node);
                $p4_assign_node->append_sibling($p8_assign_node);
                $p8_assign_node->append_sibling($p16_assign_node);
                $p16_assign_node->append_sibling($p32_assign_node);
                $p32_assign_node->append_sibling($result);

                return $p1_assign_node;
            }
            elsif ($function_name =~ /^eq_(bits|int|anything)$/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_EQUAL, [$exp1, $exp2]);
            }
            elsif ($function_name =~ /^neq_(bits|int|anything)$/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_NOT_EQUAL, [$exp1, $exp2]);
            }
            elsif ($function_name eq "gt_int") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_SIGNED_GREATER_THAN, [$exp1, $exp2]);
            }
            elsif ($function_name eq "lt_int") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_SIGNED_LESS_THAN, [$exp1, $exp2]);
            }
            elsif ($function_name eq "gteq_int") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_SIGNED_GREATER_THAN_EQUAL, [$exp1, $exp2]);
            }
            elsif ($function_name eq "lteq_int") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_SIGNED_LESS_THAN_EQUAL, [$exp1, $exp2]);
            }
            elsif ($function_name eq "pow2") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast);
                my $one_node = ASTNode->new_number_node(1);
                return ASTNode->new_func_node(OP_SHIFT_LEFT, [$one_node, $exp_node]);
            }
            elsif ($function_name eq "bitvector_concat") {
                my ($concat_id_ast, $concat_bit_ast) = @{$exps_ast};
                my $concat_id_node = $self->do_exp($concat_id_ast, $curr_set);
                my $concat_bit_hex_node = $self->do_exp($concat_bit_ast, $curr_set);
                my $concat_bit_hex = $concat_bit_hex_node->{value};
                my $concat_bit_len = length($concat_bit_hex) * 4;
                my $concat_bit_num = sprintf("%x", $concat_bit_hex);
                # Get the bit length of value
                my $concat_bit_len_node = ASTNode->new_number_node($concat_bit_len);
                my $shift_left_node = ASTNode->new_func_node(OP_SHIFT_LEFT, [$concat_id_node, $concat_bit_len_node]);
                return $concat_bit_num
                ? ASTNode->new_func_node(
                    OP_ADD,
                    [ $shift_left_node, ASTNode->new_number_node($concat_bit_num) ]
                )
                : $shift_left_node;
            }
            # to_bits converts number to bits
            # In ROSE, there is no difference, they are all integers
            # Thus, we ignore to_bits
            elsif ($function_name eq "to_bits") {
                my ($id_ast, $exp_ast) = @{$exps_ast};
                return $self->do_exp($exp_ast, $curr_set);
            }
            elsif ($function_name eq "nan_box") {
                my ($id_ast, $exp_ast) = @{$exps_ast};
                return $self->do_exp($exp_ast, $curr_set);
            }
            elsif ($function_name eq "to_bits_truncate") {
                my ($length_ast, $exp_ast) = @{$exps_ast};
                my $length_node = $self->do_exp($length_ast, $curr_set);
                my $exp_node = $self->do_exp($exp_ast, $curr_set);
                my $impl_zero_node = ASTNode->new_number_node(0);
                return ASTNode->new_func_node(OP_EXTRACT, [$exp_node, $impl_zero_node, $length_node]);
            }
            elsif ($function_name eq "bitvector_access") {
                my ($value_ast, $bit_ast) = @{$exps_ast};
                my $value_node = $self->do_exp($value_ast, $curr_set);
                my $bit_node = $self->do_exp($bit_ast, $curr_set);
                return ASTNode->new_func_node(OP_EXTRACT, [$value_node, $bit_node, $bit_node]);
            }
            elsif ($function_name eq "signed") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);
                $exp_node->append_attribute(SIGNEDNESS_ATTR, 1);
                return $exp_node;
            }
            elsif ($function_name eq "unsigned") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);
                $exp_node->append_attribute(SIGNEDNESS_ATTR, 0);
                return $exp_node;
            }
            elsif ($function_name eq "internal_error") {
                return ASTNode->new_exception_node();
            }
            # Program counter related functions
            elsif ($function_name eq "get_arch_pc") {
                return ASTNode->new_func_node(OP_GET_PC);
            }
            elsif ($function_name eq "get_next_pc") {
                return ASTNode->new_func_node(OP_GET_NEXT_PC);
            }
            elsif ($function_name eq "set_next_pc") {
                my ($id_ast) = @{$exps_ast};
                my $target = $self->do_exp($id_ast, $curr_set);
                return ASTNode->new_func_node(OP_SET_NEXT_PC, [$target]);
            }
            # Register read/write functions
            elsif ($function_name =~ /^rX_(S|bits)$/) {
                my ($id_ast) = @{$exps_ast};
                my $id_node = $self->do_exp($id_ast, $curr_set);
                my $impl_node1 = ASTNode->new_num_node(XLENBITS);
                my $impl_node2 = ASTNode->new_num_node(0);
                return ASTNode->new_func_node(OP_READ_REG, [$id_node, $impl_node1, $impl_node2]);
            }
            elsif ($function_name =~ /^wX_(S|bits)$/) {
                my ($id_ast, $exp_ast) = @{$exps_ast};
                my $id = $self->do_exp($id_ast, $curr_set);
                my $exp = $self->do_exp($exp_ast, $curr_set);
                return ASTNode->new_func_node(OP_WRITE_REG, [$id, $exp]);
            }
            elsif ($function_name =~ /^(r|w)(F|F_or_X)_(S|bits)$/) {
                die "Fatal error: Floating points not supported in ROSE C++";
                exit 1;
            }
            # Memory functions
            # For load/store instructions, ROSE use effectiveAddress to obtain the read address
            # This does not map directly to SAIL, unfortunately
            elsif ($function_name eq "mem_write_value") {
                my $id = $exps_ast->[0]->{E_id}->[0]->{Id};
                return ASTNode->new_func_node(OP_MEM_WRITE_VALUE);
            }
            elsif ($function_name eq "mem_write_ea") {
                return ASTNode->new_func_node(OP_MEM_WRITE_EA);
            }
            # Ignore bits_of_virtaddr
            # This function converts virtual address to bits
            # In ROSE, the address is already handled by the effectiveAddress function
            # So we treat this function as though nothing happened
            elsif ($function_name eq "bits_of_virtaddr") {
                my ($id_ast) = @{$exps_ast};
                return $self->do_exp($id_ast, $curr_set);
            }
            elsif ($function_name eq "currentlyEnabled") {
                my ($id_ast) = @{$exps_ast};
                my $id_node = $self->do_exp($id_ast, $curr_set);
                if ($riscv_exts->has($id_node->{value})) {
                    return ASTNode->new_func_node(OP_BOOL, [ASTNode->new_num_node(1)]);
                }
                else {
                    return ASTNode->new_func_node(OP_BOOL, [ASTNode->new_num_node(0)]);
                }
            }
            elsif ($function_name =~ /^(.*)_Exception$/) {
                return ASTNode->new_exception_node();
            }
            elsif ($function_name eq "Illegal_Instruction") {
                return ASTNode->new_exception_node();
            }
            elsif ($function_name =~ /^riscv_f(.*)$/) {
                die "Fatal error: Floating points not supported in ROSE C++";
                exit 1;
            }
            elsif ($riscv_subsets->has($function_name)) {
                return $function_name;
            }
            #else {
            #    die "$function_name does not map to ROSE C++";
            #    exit 1;
            #}
        }
        # Operators, mostly comparison operators
        elsif (exists $id_ast->{Operator}) {
            my $operator = $id_ast->{Operator};
            if ($operator eq "<_s") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_SIGNED_LESS_THAN, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq "<=_s") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_SIGNED_LESS_THAN_EQUAL, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq ">_s") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_SIGNED_GREATER_THAN, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq ">=_s") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_SIGNED_GREATER_THAN_EQUAL, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq "<_u") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_UNSIGNED_LESS_THAN, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq "<=_u") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_UNSIGNED_LESS_THAN_EQUAL, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq ">_u") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_UNSIGNED_GREATER_THAN, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq ">=_u") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(OP_IS_UNSIGNED_GREATER_THAN_EQUAL, [$exp1_node, $exp2_node]);
            }
        }
    }
    elsif (exists $ast->{E_match}) {
        my ($id_ast, $match_list_ast) = @{$ast->{E_match}};
        my $id = $self->do_exp($id_ast, $curr_set);
        my @match_list_node;
        if ($id->is_id_node() && $id->{value} eq "op") {
            @match_list_node = map {
                my ($key, $value) = @{$self->do_pexp($_, $curr_set)};
                ASTNode->new_match_op_node($key, $value);
            } @$match_list_ast;
        }
        elsif (exists $id_ast->{E_app}) {
            my $app_ast = $id_ast->{E_app};
            my $func = $app_ast->[0]->{Id};
            if ($func eq "vmem_read") {
                # offset and width are already handled by capstone
                my $source_node = $self->do_exp($app_ast->[1]->[0], $curr_set);
                my $source = $source_node->{value};

                # In sail, memory read is done using vmem_read
                # In ROSE, it needs to be broken into two steps:
                # 1. Get effective address
                # 2. Read from the address

                # First, we look for where the read value is stored
                # look for Ok pattern and ignore Err pattern
                my @ok_asts = grep {
                    $_->{Pat_exp}->[0]->{P_app}->[0]->{Id} eq "Ok"
                } @$match_list_ast;

                # Handle Ok(result), where result stores the value read
                my ($ok_node, $next_node) = @{$self->do_pexp($ok_asts[0], $curr_set)};
                my $read_result_node = $ok_node->{children}->[0];

                # Now, let's deal with the effective address
                # Dyninst combines read register and offset into the effective address
                # This is different from how SAIL handles memory read
                # SAIL use the function vmem_read(rs1, offset, width, Read(Data), al, rl, res)

                # The effective address is stored in a temporary variable in ROSE
                # Read from the effective address will be handled in the printer
                my $ea_target = TEMP_VAR;
                my $ea_target_node = ASTNode->new_var_node($ea_target);

                # Here, let's just read the effective address directly from the argument
                # So that we don't need to deconstruct the argument and rebuild it

                my $src_addr_arg_idx = $ArgXlat::sail_rose_args_map{$curr_set}->{$source};
                my $src_addr_node = ASTNode->new_id_node("args[$src_addr_arg_idx]");
                my $ea_node = ASTNode->new_func_node(OP_EFFECTIVE_ADDRESS, [$src_addr_node]);

                # Now, we construct the assignment nodes

                my $ea_assign_node = ASTNode->new_assign_node($ea_target_node, $ea_node);
                my $impl_width_bytes = ASTNode->new_id_node(WIDTH_BYTES_VAR);
                my $mem_read_node = ASTNode->new_func_node(OP_MEM_READ, [$ea_target_node, $impl_width_bytes]);
                my $mem_read_assign_node = ASTNode->new_assign_node($read_result_node, $mem_read_node);
                $ea_assign_node->append_sibling($mem_read_assign_node);

                # Finally, construct the next block node in Ok(result)
                $ea_assign_node->append_sibling($next_node);

                return $ea_assign_node;
            }
            elsif ($func eq "vmem_write") {
                my $source_node = $self->do_exp($app_ast->[1]->[0], $curr_set);
                # offset and width are already handled by capstone
                my $source = $source_node->{value};

                # In sail, memory write is done using vmem_write
                # In ROSE, it needs to be broken into two steps:
                # 1. Get effective address
                # 2. Write from the address

                # The effective address is stored in a temporary variable in ROSE
                # Write to the effective address will be handled in the printer

                my $ea_target = TEMP_VAR;
                my $ea_target_node = ASTNode->new_id_node($ea_target);

                # Here, let's just read the effective address directly from the argument
                # So that we don't need to deconstruct the argument and rebuild it

                my $src_addr_arg_idx = $ArgXlat::sail_rose_args_map{$curr_set}->{$source};
                my $src_addr_node = ASTNode->new_id_node("args[$src_addr_arg_idx]");
                my $ea_node = ASTNode->new_func_node(OP_EFFECTIVE_ADDRESS, [$src_addr_node]);
                my $ea_assign_node = ASTNode->new_assign_node($ea_target_node, $ea_node);

                # Now, we construct the write address node
                my $write_data_node = $self->do_exp($app_ast->[1]->[3], $curr_set);
                my $impl_width_bytes = ASTNode->new_id_node(WIDTH_BYTES_VAR);
                my $mem_write_node = ASTNode->new_func_node(OP_MEM_WRITE, [$ea_target_node, $impl_width_bytes, $write_data_node]);

                # Ignore Ok and Err pattern
                # They are related to whether the reservation failed
                # This cannot be possibly determined in ROSE

                $ea_assign_node->append_sibling($mem_write_node);
                return $ea_assign_node;
            }
            elsif ($func eq "mem_read") {
                # offset and width are already handled by capstone
                my $addr_node = $self->do_exp($app_ast->[1]->[1], $curr_set);

                # In sail, memory read is done using vmem_read
                # In ROSE, it needs to be broken into two steps:
                # 1. Get effective address
                # 2. Read from the address

                # First, we look for where the read value is stored
                # look for Ok pattern and ignore Err pattern
                my @ok_asts = grep {
                    $_->{Pat_exp}->[0]->{P_app}->[0]->{Id} eq "Ok"
                } @$match_list_ast;

                my ($ok_node, $next_node) = @{$self->do_pexp($ok_asts[0], $curr_set)};
                my $read_result_node = $ok_node->{children}->[0];

                # Now, we construct the assignment nodes
                
                my $impl_width_bytes = ASTNode->new_id_node(WIDTH_BYTES_VAR);
                my $mem_read_node = ASTNode->new_func_node(OP_MEM_READ, [$addr_node, $impl_width_bytes]);
                my $mem_read_assign_node = ASTNode->new_assign_node($read_result_node, $mem_read_node);

                # Finally, construct the next block node in Ok(result)
                $mem_read_assign_node->append_sibling($next_node);

                return $mem_read_assign_node;
            }
            elsif ($func eq "mem_write_value") {
                # offset and width are already handled by capstone
                my $addr_node = $self->do_exp($app_ast->[1]->[0], $curr_set);
                
                # In sail, memory read is done using vmem_read
                # In ROSE, it needs to be broken into two steps:
                # 1. Get effective address
                # 2. Read from the address
                
                # First, we look for where the read value is stored
                # look for Ok pattern and ignore Err pattern
                my @ok_asts = grep {
                    $_->{Pat_exp}->[0]->{P_app}->[0]->{Id} eq "Ok"
                    && $_->{Pat_exp}->[0]->{P_app}->[1]->[0]->{P_lit}->[0] eq "L_true"
                } @$match_list_ast;
                
                # Now, we construct the write node
                
                my $write_data_node = $self->do_exp($app_ast->[1]->[2], $curr_set);
                my $impl_width_bytes = ASTNode->new_id_node(WIDTH_BYTES_VAR);
                my $mem_write_node = ASTNode->new_func_node(OP_MEM_WRITE, [$addr_node, $impl_width_bytes, $write_data_node]);
                # Finally, construct the next block node in Ok(result)
                my $next_ast = $ok_asts[0]->{Pat_exp}->[1];
                my $next_node = $self->do_exp($next_ast, $curr_set);
                
                $mem_write_node->append_sibling($next_node);
                
                return $mem_write_node;
            }
            elsif ($func eq "mem_write_ea") {
                # Accept Ok(...)
                my @ok_asts = grep {
                    $_->{Pat_exp}->[0]->{P_app}->[0]->{Id} eq "Ok"
                } @$match_list_ast;

                my $ok_ast = $ok_asts[0]->{Pat_exp}->[1];
                my $next_node = $self->do_exp($ok_ast, $curr_set);
                return $next_node;
            }
            elsif ($func eq "ext_data_get_addr") {
                # Accept Ext_DataAddr_OK
                my @ok_asts = grep {
                    $_->{Pat_exp}->[0]->{P_app}->[0]->{Id} eq "Ext_DataAddr_OK"
                } @$match_list_ast;

                my $source_node = $self->do_exp($app_ast->[1]->[0], $curr_set);
                my $source = $source_node->{value};

                my $src_addr_arg_idx = $ArgXlat::sail_rose_args_map{$curr_set}->{$source};
                my $src_addr_node = ASTNode->new_id_node("args[$src_addr_arg_idx]");
                my $ea_node = ASTNode->new_func_node(OP_EFFECTIVE_ADDRESS, [$src_addr_node]);

                my $ea_target = $ok_asts[0]->{Pat_exp}->[0]->{P_app}->[1]->[0]->{P_id}->[0]->{Id};
                my $ea_target_node = ASTNode->new_id_node($ea_target);
                my $ea_assign_node = ASTNode->new_assign_node($ea_target_node, $ea_node);

                my $ok_ast = $ok_asts[0]->{Pat_exp}->[1];
                my $ok_asts = $self->do_exp($ok_ast, $curr_set);

                $ea_assign_node->append_sibling($ok_asts);
                return $ea_assign_node;
            }
            # ignore translateAddr
            # ROSE's effectiveAddress already handles that
            elsif ($func eq "translateAddr") {
                my $src_id;
                if (exists $app_ast->[1]->[0]->{E_id}) {
                    $src_id = $app_ast->[1]->[0]->{E_id}->[0]->{Id};
                }
                elsif (exists $app_ast->[1]->[0]->{E_app}) {
                    $src_id = $app_ast->[1]->[0]->{E_app}->[1]->[0]->{E_id}->[0]->{Id};
                }
                else {
                    die "Fatal error: unrecognized translateAddr AST";
                    exit 1;
                }
                my $src_id_node = ASTNode->new_id_node($src_id);

                # Accept Ok(...)
                my @ok_asts = grep {
                    $_->{Pat_exp}->[0]->{P_app}->[0]->{Id} eq "Ok"
                } @$match_list_ast;

                
                my $ok_tuple = $ok_asts[0]->{Pat_exp}->[0]->{P_app}->[1]->[0]->{P_tuple};
                my $target_id = $ok_tuple->[0]->[0]->{P_id}->[0]->{Id};
                my $target_id_node = ASTNode->new_id_node($target_id);
                my $assign_node = ASTNode->new_assign_node($target_id_node, $src_id_node);

                my $ok_ast = $ok_asts[0]->{Pat_exp}->[1];
                my $next_node = $self->do_exp($ok_ast, $curr_set);
                $assign_node->append_sibling($next_node);
                return $assign_node;
            }
            elsif ($func eq "ext_control_check_pc") {
                my @ok_asts = grep {
                    $_->{Pat_exp}->[0]->{P_app}->[0]->{Id} eq "Ext_ControlAddr_OK"
                } @$match_list_ast;
                my ($ok_node, $next_node) = @{$self->do_pexp($ok_asts[0], $curr_set)};
                return $next_node;
            }
            # Now, look for generic cases
            # match ... None ... Some ...
            my ($match_value_node1, $match_expr_node1) = @{$self->do_pexp($match_list_ast->[0], $curr_set)};
            my ($match_value_node2, $match_expr_node2) = @{$self->do_pexp($match_list_ast->[1], $curr_set)};
            if ($match_value_node1->is_app_node() && $match_value_node2->is_app_node()) {
                if ($match_value_node1->{value} eq "Some" && $match_value_node2->{value} eq "None") {
                    my $id_node = $match_value_node1->{children}->[0];
                    my $expr_node = $self->do_exp($app_ast->[1]->[0], $curr_set);
                    my $assign_node = ASTNode->new_assign_node($id_node, $expr_node);
                    $assign_node->append_sibling($match_expr_node1);
                    return $assign_node;
                }
                elsif ($match_value_node1->{value} eq "None" && $match_value_node2->{value} eq "Some") {
                    my $id_node = $match_value_node2->{children}->[0];
                    my $expr_node = $self->do_exp($app_ast->[1]->[0], $curr_set);
                    my $assign_node = ASTNode->new_assign_node($id_node, $expr_node);
                    $assign_node->append_sibling($match_expr_node2);
                    return $assign_node;
                }
            }
        }
        else {
            die "Fatal error: this match statement has no direct mapping to ROSE";
            exit 1;
        }
        return ASTNode->new_match_node($id, \@match_list_node);
    }
    elsif (exists $ast->{E_if}) {
        # Important: We don't deal with if-then-else blocks because they do not match to ROSE
        my ($cond_ast, $if_ast, $then_ast) = @{$ast->{E_if}};
        my $cond_node = $self->do_exp($cond_ast, $curr_set);
        my $if_node = $self->do_exp($if_ast, $curr_set);
        my $then_node = $self->do_exp($then_ast, $curr_set);

        # If one of the if-then-else statement returns an exception
        # We ignore the exception
        my $if_exception = 0;
        my $then_exception = 0;
        if ($if_node->is_block_node() && @{$if_node->{children}} == 1 && $if_node->{children}->[0]->is_exception_node()) {
            $if_exception = 1;
        }
        if ($then_node->is_block_node() && @{$then_node->{children}} == 1 && $then_node->{children}->[0]->is_exception_node()) {
            $then_exception = 1;
        }
        # If both returns exception, we return null node
        if ($if_exception && $then_exception) {
            return ASTNode->new_null_node();
        }
        elsif ($if_exception) {
            return $then_node;
        }
        elsif ($then_exception) {
            return $if_node;
        }

        # For if-then-else block, if the conditional is a numeric value (boolean, int, ...), it can be mapped to ternary (?:)
        # Variables that are numeric in our ROSE code are: width and signedness
        # Others are SValuePtr
        if ($cond_node->is_id_node() && ($cond_node->{value} eq WIDTH_BYTES_VAR || $cond_node->{value} eq IS_UNSIGNED_VAR)) {
            return ASTNode->new_ternary_node($cond_node, $if_node, $then_node);
        }

        return ASTNode->new_func_node(OP_IF_THEN_ELSE, [$cond_node, $if_node, $then_node]);
    }
    elsif (exists $ast->{E_id}) {
        my ($id_ast) = @{$ast->{E_id}};
        my $id = $id_ast->{Id};
        # Ignore RETIRE_SUCCESS and RETIRE_FAIL
        if ($id eq "RETIRE_SUCCESS" || $id eq "RETIRE_FAIL") {
            return ASTNode->new_return_node();
        }
        # Remove invalid identifiers that are valid in SAIL
        $id =~ s/'/_/g;
        # Immediates (imm and shamt) need to be read in ROSE
        if ($id =~ /^(imm|shamt)$/) {
            my $id_node = ASTNode->new_id_node("imm");
            my $impl_node1 = ASTNode->new_num_node(XLENBITS);
            my $impl_node2 = ASTNode->new_num_node(0);
            return ASTNode->new_func_node(OP_READ_IMM, [$id_node, $impl_node1, $impl_node2]);
        }
        # In RISC-V SAIL, xlen is assigned to 64, which is XLENBITS in ROSE
        if ($id eq XLEN_VAR) {
            return ASTNode->new_num_node(XLENBITS);
        }
        # In RISC-V SAIL, log2_xlen is 6
        if ($id eq LOG2_XLEN_VAR) {
            return ASTNode->new_num_node(LOG2_XLENBITS);
        }
        return ASTNode->new_id_node($id);
    }
    elsif (exists $ast->{E_lit}) {
        my ($lit_ast) = @{$ast->{E_lit}};
        if (exists $lit_ast->{L_num}) {
            my $num_val = $lit_ast->{L_num};
            return ASTNode->new_num_node($num_val);
        }
        elsif (exists $lit_ast->{L_hex}) {
            my $hex_val = $lit_ast->{L_hex};
            return ASTNode->new_hex_node($hex_val);
        }
        elsif (exists $lit_ast->{L_bin}) {
            my $bin_val = $lit_ast->{L_bin};
            return ASTNode->new_bin_node($bin_val);
        }
    }
    elsif (exists $ast->{E_field}) {
        my $var = $ast->{E_field}->[0]->{E_id}->[0]->{Id};
        my $field = $ast->{E_field}->[1]->{Id};
        return ASTNode->new_field_node($var, $field);
    }
    elsif (exists $ast->{E_assign}) {
        my ($var_ast, $exp_ast) = @{$ast->{E_assign}};
        my $var_node = $self->do_lexp($var_ast, $curr_set);
        my $exp_node = $self->do_exp($exp_ast, $curr_set);
        return ASTNode->new_assign_node($var_node, $exp_node);
    }
    elsif (exists $ast->{E_assert}) {
        # ignore all asserts
        return ASTNode->new_null_node();
    }
    return ASTNode->new_null_node();
}

1;
