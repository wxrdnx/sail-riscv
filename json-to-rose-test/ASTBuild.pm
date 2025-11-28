package ASTBuild;

use strict;
use warnings;
use Exporter 'import';

use lib "$FindBin::Bin";
use ASTNode;
use ASTType;
use ParserConst;

use Data::Dumper;

sub parse_ast {
    my ($self, $ast, $curr_set) = @_;
    return $self->do_exp($ast, $curr_set);
}

sub do_pat {
    my ($self, $ast, $curr_set) = @_;
    if (exists $ast->{"P_typ"}) {
        # Ignore type annotation
        my (undef, $p_id) = @{$ast->{"P_typ"}};
        my $id = $p_id->{"P_id"}->[0]->{"Id"};
        return ASTNode->new_var_node($id);
    }
    elsif (exists $ast->{"P_id"}) {
        my $p_id = $ast->{"P_id"}->[0]->{"Id"};
        return ASTNode->new_var_node($p_id);
    }
    elsif (exists $ast->{"P_var"}) {
        my $p_id = $ast->{"P_var"}->[0]->{"P_id"}->[0]->{"Id"};
        return ASTNode->new_var_node($p_id);
    }
    elsif (exists $ast->{"P_app"}) {
        my $app = $ast->{"P_app"};
        my $id = $app->[0]->{"Id"};
        my @args = map {$self->do_pat($_, $curr_set)} @{$app->[1]};
        return ASTNode->new_app_node($id, \@args);
    }
    elsif (exists $ast->{"P_tuple"}) {
        my $tuple = $ast->{"P_tuple"}->[0];
        my @tuple_elem = map {$self->do_pat($_, $curr_set)} @$tuple;
        return ASTNode->new_tuple_node(\@tuple_elem);
    }
    elsif (exists $ast->{"P_wild"}) {
        return ASTNode->new_wild_node();
    }
}

sub do_pexp {
    my ($self, $ast, $curr_set) = @_;
    if (exists $ast->{"Pat_exp"}) {
        my ($key_ast, $val_ast) = @{$ast->{"Pat_exp"}};
        return ($self->do_pat($key_ast, $curr_set), $self->do_exp($val_ast), $curr_set);
    }
}

sub do_letbind {
    my ($self, $ast, $curr_set) = @_;
    my ($pat_ast, $exp_ast) = @{$ast->{"LB_val"}};

    # Ignore redundant assignments in C-extensions
    if ($curr_set =~ /^C_.*$/) {
        return ASTNode->new_null_node();
    }
    # Ignore type-level variable binding
    if (exists $pat_ast->{"P_var"}->[1]->{"TP_var"}) {
        return ASTNode->new_null_node();
    }

    my $id = $self->do_pat($pat_ast, $curr_set);
    my $exp = $self->do_exp($exp_ast, $curr_set);
    if ($id->{type} == ASTType::NULL || $exp->{type} == ASTType::NULL) {
        return ASTNode->new_null_node();
    }
    return ASTNode->new_assign_node($id, $exp);
}

sub do_exp {
    my ($self, $ast, $curr_set) = @_;
    if (exists $ast->{"E_block"}) {
        my ($exps_ast) = @{$ast->{"E_block"}};
        my @asts = map { $self->do_exp($_, $curr_set); } @$exps_ast;
        @asts = grep { !$_->is_null_node() } @asts;
        return ASTNode->new_block_node(\@asts);
    }
    elsif (exists $ast->{"E_let"}) {
        my ($letbind_ast, $exp_ast) = @{$ast->{"E_let"}};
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
    elsif (exists $ast->{"E_app"}) {
        my ($id_ast, $exps_ast) = @{$ast->{"E_app"}};
        if (exists $id_ast->{"Id"}) {
            my $function_name = $id_ast->{"Id"};
            if ($function_name eq "execute" && $curr_set =~ /^C_.*$/) {
                my ($exp) = @{$exps_ast};
                my $conv_type = $exp->{"E_app"}->[0]->{"Id"};
                my $conv_insn_index = $ArgXlat::c_insn_new_insn{$curr_set};
                my $conv_args_tuple = $exp->{"E_app"}->[1]->[0]->{"E_tuple"};
                my $conv_insn = $conv_insn_index != -1
                ? $conv_args_tuple->[0]->[$conv_insn_index]->{"E_id"}->[0]->{"Id"}
                : $conv_type;
                $conv_insn = $conv_insn =~ /^RISCV_(.*)$/ ? $1 : $conv_insn;
                $conv_insn = lc($conv_insn) =~ tr/./_/r;
                my $exec_node = ASTNode->new_convert_node($conv_insn, $conv_type);
                if ($conv_insn =~ /^LOAD$/) {
                    my $is_unsigned = ($conv_args_tuple->[0]->[3]->{"E_lit"}->[0]) eq "L_true";
                    my $width_bytes = $conv_args_tuple->[0]->[4]->{"E_lit"}->[0]->{"L_num"};
                    $exec_node->append_attribute(ParserConst::IS_UNSIGNED_VAR, $is_unsigned);
                    $exec_node->append_attribute(ParserConst::WIDTH_BYTES_VAR, $width_bytes);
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
                return ASTNode->new_func_node(ASTType::OP_SIGN_EXTEND, [$exp2_node, $exp1_node]);
            }
            # Arithmetics, boolean logic operators, comparison operators, and sign/zero extensions
            elsif ($function_name eq "zero_extend") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_ZERO_EXTEND, [$exp2_node, $exp1_node]);
            }
            elsif ($function_name eq "extend_value") {
                my ($is_unsigned_ast, $result_ast) = @{$exps_ast};
                my $result_node = $self->do_exp($result_ast);
                return ASTNode->new_func_node(ASTType::OP_EXTEND_VALUE, [$result_node]);
            }
            elsif ($function_name eq "subrange_bits") {
                my ($value_ast, $high_bit_ast, $low_bit_ast) = @{$exps_ast};
                my $value_node = $self->do_exp($value_ast, $curr_set);
                my $high_bit_node = $self->do_exp($high_bit_ast, $curr_set);
                my $low_bit_node = $self->do_exp($low_bit_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_EXTRACT, [$value_node, $low_bit_node, $high_bit_node]);
            }
            elsif ($function_name eq "negate_atom") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_NEG, [$exp_node]);
            }
            elsif ($function_name =~ /add_(bits|vec|atom)/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_ADD, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name =~ /sub_(bits|vec|atom)/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_SUB, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "mult_atom") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_MUL, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "quot_round_zero") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_DIV_QUOT, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "rem_round_zero") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_DIV_REM, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "shift_bits_left") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_SHIFT_LEFT, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "shift_bits_right") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_SHIFT_RIGHT, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "shift_bits_right_arith" || $function_name =~ /shift_right_arith(32|64)/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_SHIFT_RIGHT_ARITH, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name =~ "and_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(ASTType::OP_BITWISE_AND, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "or_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(ASTType::OP_BITWISE_OR, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "xor_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(ASTType::OP_BITWISE_XOR, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "not_bool") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);

                return ASTNode->new_func_node(ASTType::OP_BITWISE_NOT, [$exp_node]);
            }
            elsif ($function_name =~ "and_bool") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(ASTType::OP_BOOL_AND, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "or_bool") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(ASTType::OP_BOOL_OR, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "not_bool") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(ASTType::OP_BOOL_NOT, [$exp1_node, $exp2_node]);
            }
            elsif ($function_name eq "bool_to_bits") {
                # In C++ ROSE, bool is the same as int, so do nothing
                my ($exp_ast) = @{$exps_ast};
                return $self->do_exp($exp_ast, $curr_set);
            }
            elsif ($function_name eq "bool_bits_forwards") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);
                my $impl_node1 = ASTNode->new_value_node(1);
                my $impl_node2 = ASTNode->new_value_node(0);

                return ASTNode->new_func_node(ASTType::OP_TO_BOOL, [$exp_node, $impl_node1, $impl_node2]);
            }
            elsif ($function_name eq "zeros") {
                return ASTNode->new_value_node(0);
            }
            elsif ($function_name =~ /eq_(bits|int)/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_EQUAL, [$exp1, $exp2]);
            }
            elsif ($function_name =~ /neq_(bits|int)/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_NOT_EQUAL, [$exp1, $exp2]);
            }
            elsif ($function_name eq "gt_int") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_SIGNED_GREATER_THAN, [$exp1, $exp2]);
            }
            elsif ($function_name eq "lt_int") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_SIGNED_LESS_THAN, [$exp1, $exp2]);
            }
            elsif ($function_name eq "gteq_int") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_SIGNED_GREATER_THAN_EQUAL, [$exp1, $exp2]);
            }
            elsif ($function_name eq "lteq_int") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_SIGNED_LESS_THAN_EQUAL, [$exp1, $exp2]);
            }
            elsif ($function_name eq "pow2") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast);
                my $one_node = ASTNode->new_value_node(1);
                return ASTNode->new_func_node(ASTType::OP_SHIFT_LEFT, [$one_node, $exp_node]);
            }
            elsif ($function_name eq "bitvector_concat") {
                my ($concat_id_ast, $concat_bit_ast) = @{$exps_ast};
                my $concat_id_node = $self->do_exp($concat_id_ast, $curr_set);
                my $concat_bit_hex_node = $self->do_exp($concat_bit_ast, $curr_set);
                my $concat_bit_hex = $concat_bit_hex_node->{value};
                my $concat_bit_len = length($concat_bit_hex) * 4;
                my $concat_bit_num = sprintf("%x", $concat_bit_hex);
                # Get the bit length of value
                my $impl_node = ASTNode->new_value_node(ParserConst::XLENBITS);
                my $concat_bit_len_node = ASTNode->new_value_node($concat_bit_len);
                my $number_func_node = ASTNode->new_func_node(ASTType::OP_NUMBER, [$impl_node, $concat_bit_len_node]);
                my $shift_left_node = ASTNode->new_func_node(ASTType::OP_SHIFT_LEFT, [$concat_id_node, $number_func_node]);
                return $concat_bit_num
                ? ASTNode->new_func_node(
                    ASTType::OP_ADD,
                    [ $shift_left_node, ASTNode->new_value_node($concat_bit_num) ]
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
            elsif ($function_name eq "to_bits_truncate") {
                my ($length_ast, $exp_ast) = @{$exps_ast};
                my $length_node = $self->do_exp($length_ast, $curr_set);
                my $exp_node = $self->do_exp($exp_ast, $curr_set);
                my $impl_zero_node = ASTNode->new_value_node(0);
                return ASTNode->new_func_node(ASTType::OP_EXTRACT, [$exp_node, $impl_zero_node, $length_node]);
            }
            elsif ($function_name eq "signed") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);
                $exp_node->append_attribute(ParserConst::SIGNEDNESS_ATTR, 1);
                return $exp_node;
            }
            elsif ($function_name eq "unsigned") {
                my ($exp_ast) = @{$exps_ast};
                my $exp_node = $self->do_exp($exp_ast, $curr_set);
                $exp_node->append_attribute(ParserConst::SIGNEDNESS_ATTR, 0);
                return $exp_node;
            }
            # Program counter related functions
            elsif ($function_name eq "get_arch_pc") {
                return ASTNode->new_func_node(ASTType::OP_GET_PC);
            }
            elsif ($function_name eq "get_next_pc") {
                return ASTNode->new_func_node(ASTType::OP_GET_NEXT_PC);
            }
            elsif ($function_name eq "set_next_pc") {
                my ($id_ast) = @{$exps_ast};
                my $target = $self->do_exp($id_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_SET_NEXT_PC, [$target]);
            }
            # Register read/write functions
            elsif ($function_name eq "rX_bits") {
                my ($id_ast) = @{$exps_ast};
                my $id_node = $self->do_exp($id_ast, $curr_set);
                my $impl_node1 = ASTNode->new_value_node(ParserConst::XLENBITS);
                my $impl_node2 = ASTNode->new_value_node(0);
                return ASTNode->new_func_node(ASTType::OP_READ_REG, [$id_node, $impl_node1, $impl_node2]);
            }
            elsif ($function_name eq "wX_bits") {
                my ($id_ast, $exp_ast) = @{$exps_ast};
                my $id = $self->do_exp($id_ast, $curr_set);
                my $exp = $self->do_exp($exp_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_WRITE_REG, [$id, $exp]);
            }
            # Memory functions
            # For load/store instructions, ROSE use effectiveAddress to obtain the read address
            # This does not map directly to SAIL, unfortunately
            elsif ($function_name eq "mem_write_value") {
                my $id = $exps_ast->[0]->{"E_id"}->[0]->{"Id"};
                return ASTNode->new_func_node(ASTType::OP_MEM_WRITE_VALUE);
            }
            elsif ($function_name eq "mem_write_ea") {
                return ASTNode->new_func_node(ASTType::OP_MEM_WRITE_EA);
            }
            # Ignore bits_of_virtaddr
            # This function converts virtual address to bits
            # In ROSE, the address is already handled by the effectiveAddress function
            # So we treat this function as though nothing happened
            elsif ($function_name eq "bits_of_virtaddr") {
                my ($id_ast) = @{$exps_ast};
                return $self->do_exp($id_ast, $curr_set);
            }
            elsif ($ParserConst::riscv_subsets->has($function_name)) {
                return $function_name;
            }
        }
        # Operators, mostly comparison operators
        elsif (exists $id_ast->{"Operator"}) {
            my $operator = $id_ast->{"Operator"};
            if ($operator eq "<_s") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_SIGNED_LESS_THAN, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq "<=_s") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_SIGNED_LESS_THAN_EQUAL, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq ">_s") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_SIGNED_GREATER_THAN, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq ">=_s") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_SIGNED_GREATER_THAN_EQUAL, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq "<_u") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_UNSIGNED_LESS_THAN, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq "<=_u") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_UNSIGNED_LESS_THAN_EQUAL, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq ">_u") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_UNSIGNED_GREATER_THAN, [$exp1_node, $exp2_node]);
            }
            elsif ($operator eq ">=_u") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1_node = $self->do_exp($exp1_ast, $curr_set);
                my $exp2_node = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_UNSIGNED_GREATER_THAN_EQUAL, [$exp1_node, $exp2_node]);
            }
        }
    }
    elsif (exists $ast->{"E_match"}) {
        my ($id_ast, $match_list_ast) = @{$ast->{"E_match"}};
        my $id = $self->do_exp($id_ast, $curr_set);
        my @match_list_node;
        if ($id->{type} == ASTType::LIT_ID && $id->{value} eq "op") {
            @match_list_node = map {
                my ($key, $value) = $self->do_pexp($_, $curr_set);
                ASTNode->new_match_op_node($key, $value);
            } @$match_list_ast;
        }
        elsif (exists $id_ast->{"E_app"}) {
            my $app_ast = $id_ast->{"E_app"};
            my $func = $app_ast->[0]->{"Id"};
            if ($func eq "vmem_read") {
                # offset and width are already handled by capstone
                my $source = $app_ast->[1]->[0]->{"E_id"}->[0]->{"Id"};

                # In sail, memory read is done using vmem_read
                # In ROSE, it needs to be broken into two steps:
                # 1. Get effective address
                # 2. Read from the address

                # First, we look for where the read value is stored
                # look for Ok pattern and ignore Err pattern
                my @ok_node = grep {
                    $_->{"Pat_exp"}->[0]->{"P_app"}->[0]->{"Id"} eq "Ok"
                } @$match_list_ast;

                # Handle Ok(result), where result stores the value read
                my $read_result = $ok_node[0]->{"Pat_exp"}->[0]->{"P_app"}->[1]->[0];
                my $read_result_id = $read_result->{"P_id"}->[0]->{"Id"};
                my $read_result_node = ASTNode->new_id_node($read_result_id);

                # Now, let's deal with the effective address
                # Dyninst combines read register and offset into the effective address
                # This is different from how SAIL handles memory read
                # SAIL use the function vmem_read(rs1, offset, width, Read(Data), al, rl, res)

                # The effective address is stored in a temporary variable in ROSE
                # Read from the effective address will be handled in the printer
                my $ea_target = ParserConst::TEMP_VAR;
                my $ea_target_node = ASTNode->new_id_node($ea_target);

                # Here, let's just read the effective address directly from the argument
                # So that we don't need to deconstruct the argument and rebuild it

                my $src_addr_arg_idx = $ArgXlat::sail_rose_args_map{$curr_set}->{$source};
                my $src_addr_node = ASTNode->new_id_node("args[$src_addr_arg_idx]");
                my $ea_node = ASTNode->new_func_node(ASTType::OP_EFFECTIVE_ADDRESS, [$src_addr_node]);

                # Now, we construct the assignment nodes

                my $ea_assign_node = ASTNode->new_assign_node($ea_target_node, $ea_node);
                my $impl_width_bytes = ASTNode->new_id_node(ParserConst::WIDTH_BYTES_VAR);
                my $mem_read_node = ASTNode->new_func_node(ASTType::OP_MEM_READ, [$ea_target_node, $impl_width_bytes]);
                my $mem_read_assign_node = ASTNode->new_assign_node($read_result_node, $mem_read_node);
                $ea_assign_node->append_sibling($mem_read_assign_node);

                # Finally, construct the next block node in Ok(result)
                my $next_ast = $ok_node[0]->{"Pat_exp"}->[1];
                my $next_node = $self->do_exp($next_ast, $curr_set);
                $ea_assign_node->append_sibling($next_node);

                return $ea_assign_node;
            }
            elsif ($func eq "vmem_write") {
                # offset and width are already handled by capstone
                my $source = $app_ast->[1]->[0]->{"E_id"}->[0]->{"Id"};

                # In sail, memory write is done using vmem_write
                # In ROSE, it needs to be broken into two steps:
                # 1. Get effective address
                # 2. Write from the address

                # The effective address is stored in a temporary variable in ROSE
                # Write to the effective address will be handled in the printer

                my $ea_target = ParserConst::TEMP_VAR;
                my $ea_target_node = ASTNode->new_id_node($ea_target);

                # Here, let's just read the effective address directly from the argument
                # So that we don't need to deconstruct the argument and rebuild it

                my $src_addr_arg_idx = $ArgXlat::sail_rose_args_map{$curr_set}->{$source};
                my $src_addr_node = ASTNode->new_id_node("args[$src_addr_arg_idx]");
                my $ea_node = ASTNode->new_func_node(ASTType::OP_EFFECTIVE_ADDRESS, [$src_addr_node]);
                my $ea_assign_node = ASTNode->new_assign_node($ea_target_node, $ea_node);

                # Now, we construct the write address node
                my $write_data = $app_ast->[1]->[3]->{"E_id"}->[0]->{"Id"};
                my $write_data_node = ASTNode->new_id_node($write_data);
                my $impl_width_bytes = ASTNode->new_id_node(ParserConst::WIDTH_BYTES_VAR);
                my $mem_write_node = ASTNode->new_func_node(ASTType::OP_MEM_WRITE, [$ea_target_node, $impl_width_bytes, $write_data_node]);

                # Ignore Ok and Err pattern
                # They are related to whether the reservation failed
                # This cannot be possibly determined in ROSE

                $ea_assign_node->append_sibling($mem_write_node);
                return $ea_assign_node;
            }
            elsif ($func eq "mem_read") {
                # offset and width are already handled by capstone
                my $addr = $app_ast->[1]->[1]->{"E_id"}->[0]->{"Id"};
                my $addr_node = ASTNode->new_id_node($addr);

                # In sail, memory read is done using vmem_read
                # In ROSE, it needs to be broken into two steps:
                # 1. Get effective address
                # 2. Read from the address

                # First, we look for where the read value is stored
                # look for Ok pattern and ignore Err pattern
                my @ok_node = grep {
                    $_->{"Pat_exp"}->[0]->{"P_app"}->[0]->{"Id"} eq "Ok"
                } @$match_list_ast;

                # Handle Ok(result), where result stores the value read
                my $read_result = $ok_node[0]->{"Pat_exp"}->[0]->{"P_app"}->[1]->[0];
                my $read_result_id = $read_result->{"P_id"}->[0]->{"Id"};
                my $read_result_node = ASTNode->new_id_node($read_result_id);

                # Now, we construct the assignment nodes
                
                my $impl_width_bytes = ASTNode->new_id_node(ParserConst::WIDTH_BYTES_VAR);
                my $mem_read_node = ASTNode->new_func_node(ASTType::OP_MEM_READ, [$addr_node, $impl_width_bytes]);
                my $mem_read_assign_node = ASTNode->new_assign_node($read_result_node, $mem_read_node);

                # Finally, construct the next block node in Ok(result)
                my $next_ast = $ok_node[0]->{"Pat_exp"}->[1];
                my $next_node = $self->do_exp($next_ast, $curr_set);

                $mem_read_assign_node->append_sibling($next_node);

                return $mem_read_assign_node;
            }
            elsif ($func eq "mem_write_value") {
                # offset and width are already handled by capstone
                my $addr = $app_ast->[1]->[0]->{"E_id"}->[0]->{"Id"};
                my $addr_node = ASTNode->new_id_node($addr);
                
                # In sail, memory read is done using vmem_read
                # In ROSE, it needs to be broken into two steps:
                # 1. Get effective address
                # 2. Read from the address
                
                # First, we look for where the read value is stored
                # look for Ok pattern and ignore Err pattern
                my @ok_node = grep {
                    $_->{"Pat_exp"}->[0]->{"P_app"}->[0]->{"Id"} eq "Ok"
                    && $_->{"Pat_exp"}->[0]->{"P_app"}->[1]->[0]->{"P_lit"}->[0] eq "L_true"
                } @$match_list_ast;
                
                # Now, we construct the write node
                
                my $write_data_node = $self->do_exp($app_ast->[1]->[2], $curr_set);
                my $impl_width_bytes = ASTNode->new_id_node(ParserConst::WIDTH_BYTES_VAR);
                my $mem_write_node = ASTNode->new_func_node(ASTType::OP_MEM_WRITE, [$addr_node, $impl_width_bytes, $write_data_node]);
                # Finally, construct the next block node in Ok(result)
                my $next_ast = $ok_node[0]->{"Pat_exp"}->[1];
                my $next_node = $self->do_exp($next_ast, $curr_set);
                
                $mem_write_node->append_sibling($next_node);
                
                return $mem_write_node;
            }
            elsif ($func eq "mem_write_ea") {
                # Accept Ok(...)
                my @ok_nodes = grep {
                    $_->{"Pat_exp"}->[0]->{"P_app"}->[0]->{"Id"} eq "Ok"
                } @$match_list_ast;

                my $ok_ast = $ok_nodes[0]->{"Pat_exp"}->[1];
                my $next_node = $self->do_exp($ok_ast, $curr_set);
                return $next_node;
            }
            elsif ($func eq "ext_data_get_addr") {
                # Accept Ext_DataAddr_OK
                my @ok_asts = grep {
                    $_->{"Pat_exp"}->[0]->{"P_app"}->[0]->{"Id"} eq "Ext_DataAddr_OK"
                } @$match_list_ast;

                my $source = $app_ast->[1]->[0]->{"E_id"}->[0]->{"Id"};
                my $source_node = ASTNode->new_id_node($source);

                my $src_addr_arg_idx = $ArgXlat::sail_rose_args_map{$curr_set}->{$source};
                my $src_addr_node = ASTNode->new_id_node("args[$src_addr_arg_idx]");
                my $ea_node = ASTNode->new_func_node(ASTType::OP_EFFECTIVE_ADDRESS, [$src_addr_node]);

                my $ea_target = $ok_asts[0]->{"Pat_exp"}->[0]->{"P_app"}->[1]->[0]->{"P_id"}->[0]->{"Id"};
                my $ea_target_node = ASTNode->new_id_node($ea_target);
                my $ea_assign_node = ASTNode->new_assign_node($ea_target_node, $ea_node);

                my $ok_ast = $ok_asts[0]->{"Pat_exp"}->[1];
                my $ok_node = $self->do_exp($ok_ast, $curr_set);

                $ea_assign_node->append_sibling($ok_node);
                return $ea_assign_node;
            }
            # ignore translateAddr
            # ROSE's effectiveAddress already handles that
            elsif ($func eq "translateAddr") {
                my $src_id;
                if (exists $app_ast->[1]->[0]->{"E_id"}) {
                    $src_id = $app_ast->[1]->[0]->{"E_id"}->[0]->{"Id"};
                }
                elsif (exists $app_ast->[1]->[0]->{"E_app"}) {
                    $src_id = $app_ast->[1]->[0]->{"E_app"}->[1]->[0]->{"E_id"}->[0]->{"Id"};
                }
                else {
                    die "Fatal error: unrecognized translateAddr AST";
                    exit 1;
                }
                my $src_id_node = ASTNode->new_id_node($src_id);

                # Accept Ok(...)
                my @ok_nodes = grep {
                    $_->{"Pat_exp"}->[0]->{"P_app"}->[0]->{"Id"} eq "Ok"
                } @$match_list_ast;

                
                my $ok_tuple = $ok_nodes[0]->{"Pat_exp"}->[0]->{"P_app"}->[1]->[0]->{"P_tuple"};
                my $target_id = $ok_tuple->[0]->[0]->{"P_id"}->[0]->{"Id"};
                my $target_id_node = ASTNode->new_id_node($target_id);
                my $assign_node = ASTNode->new_assign_node($target_id_node, $src_id_node);

                my $ok_ast = $ok_nodes[0]->{"Pat_exp"}->[1];
                my $next_node = $self->do_exp($ok_ast, $curr_set);
                $assign_node->append_sibling($next_node);
                return $assign_node;
            }
        }
        else {
            die "Fatal error: this match statement has no direct mapping to ROSE";
            exit 1;
        }
        return ASTNode->new_match_node($id, \@match_list_node);
    }
    elsif (exists $ast->{"E_if"}) {
        # Important: We don't deal with if-then-else blocks because they do not match to ROSE
        my ($cond_ast, $if_ast, $then_ast) = @{$ast->{"E_if"}};
        if (exists $if_ast->{"E_block"} || exists $then_ast->{"E_block"}) {
            die "Fatal error: The SAIL if-else statement contains block, which cannot be translated to ROSE";
            exit 1;
        }
        # For if-then-else block, if the conditional is a numeric value (boolean, int, ...), it can be mapped to ternary (?:)
        # Variables that are numeric in our ROSE code are: width and signedness
        # Others are SValuePtr
        my $cond_node = $self->do_exp($cond_ast, $curr_set);
        my $if_node = $self->do_exp($if_ast, $curr_set);
        my $then_node = $self->do_exp($then_ast, $curr_set);

        if ($cond_node->is_id_node() && ($cond_node->{value} eq ParserConst::WIDTH_BYTES_VAR || $cond_node->{value} eq ParserConst::IS_UNSIGNED_VAR)) {
            return ASTNode->new_ternary_node($cond_node, $if_node, $then_node);
        }

        return ASTNode->new_func_node(ASTType::OP_IF_THEN_ELSE, [$cond_node, $if_node, $then_node]);
    }
    elsif (exists $ast->{"E_id"}) {
        my ($id_ast) = @{$ast->{"E_id"}};
        my $id = $id_ast->{"Id"};
        # Ignore RETIRE_SUCCESS and RETIRE_FAIL
        if ($id eq "RETIRE_SUCCESS" || $id eq "RETIRE_FAIL") {
            return ASTNode->new_return_node();
        }
        # Remove invalid identifiers that are valid in SAIL
        $id =~ s/'/_/g;
        # Immediates (imm and shamt) need to be read in ROSE
        if ($id =~ /^(imm|shamt)$/) {
            my $id_node = ASTNode->new_id_node($id);
            my $impl_node1 = ASTNode->new_value_node(ParserConst::XLENBITS);
            my $impl_node2 = ASTNode->new_value_node(0);
            return ASTNode->new_func_node(ASTType::OP_READ_IMM, [$id_node, $impl_node1, $impl_node2]);
        }
        # In RISC-V SAIL, xlen is assigned to 64, which is XLENBITS in ROSE
        if ($id eq "xlen") {
            return ASTNode->new_value_node(ParserConst::XLENBITS);
        }
        return ASTNode->new_id_node($id);
    }
    elsif (exists $ast->{"E_lit"}) {
        my ($lit_ast) = @{$ast->{"E_lit"}};
        if (exists $lit_ast->{"L_num"}) {
            my $num_val = $lit_ast->{"L_num"};
            return ASTNode->new_value_node($num_val);
        }
        elsif (exists $lit_ast->{"L_hex"}) {
            my $hex_val = $lit_ast->{"L_hex"};
            return ASTNode->new_hex_node($hex_val);
        }
    }
    elsif (exists $ast->{"E_field"}) {
        my $var = $ast->{"E_field"}->[0]->{"E_id"}->[0]->{"Id"};
        my $field = $ast->{"E_field"}->[1]->{"Id"};
        return ASTNode->new_field_node($var, $field);
    }
    elsif (exists $ast->{"E_assert"}) {
        # ignore all asserts
        return ASTNode->new_null_node();
    }
    return ASTNode->new_null_node();
}

1;
