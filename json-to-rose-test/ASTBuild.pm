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
        return ASTNode->new(type => ASTType::EXP_TUPLE, children => \@tuple_elem);
    }
    elsif (exists $ast->{"P_wild"}) {
        return ASTNode->new(type => ASTType::EXP_WILD);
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
            if ($function_name eq "sign_extend") {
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
                my ($exp1_ast, $exp2_ast, $exp3_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                my $exp3 = $self->do_exp($exp3_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_EXTRACT, [$exp1, $exp2, $exp3]);
            }
            elsif ($function_name =~ /add_(bits|vec|atom)/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_ADD, [$exp1, $exp2]);
            }
            elsif ($function_name =~ /sub_(bits|vec|atom)/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_SUB, [$exp1, $exp2]);
            }
            elsif ($function_name eq "shift_bits_left") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_SHIFT_LEFT, [$exp1, $exp2]);
            }
            elsif ($function_name eq "shift_bits_right") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_SHIFT_RIGHT, [$exp1, $exp2]);
            }
            elsif ($function_name eq "shift_bits_right_arith" || $function_name =~ /shift_right_arith(32|64)/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_SHIFT_RIGHT_ARITH, [$exp1, $exp2]);
            }
            elsif ($function_name eq "and_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(ASTType::OP_BITWISE_AND, [$exp1, $exp2]);
            }
            elsif ($function_name eq "or_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(ASTType::OP_BITWISE_OR, [$exp1, $exp2]);
            }
            elsif ($function_name eq "xor_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);

                return ASTNode->new_func_node(ASTType::OP_BITWISE_XOR, [$exp1, $exp2]);
            }
            elsif ($function_name eq "bool_to_bits") {
                # In C++ ROSE, bool is the same as int, so do nothing
                my ($exp_ast) = @{$exps_ast};
                return $self->do_exp($exp_ast, $curr_set);
            }
            elsif ($function_name eq "eq_bits") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_EQUAL, [$exp1, $exp2]);
            }
            elsif ($function_name eq "neq_bits") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = $self->do_exp($exp1_ast, $curr_set);
                my $exp2 = $self->do_exp($exp2_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_IS_NOT_EQUAL, [$exp1, $exp2]);
            }
            elsif ($function_name eq "bitvector_concat") {
                my ($concat_id_ast, $concat_bit_ast) = @{$exps_ast};
                my $concat_id_node = $self->do_exp($concat_id_ast, $curr_set);
                my $concat_bit_hex_node = $self->do_exp($concat_bit_ast, $curr_set);
                my $concat_bit_hex = $concat_bit_hex_node->{value};
                my $concat_bit_len = length($concat_bit_hex) * 4;
                my $concat_bit_num = sprintf("%x", $concat_bit_hex);
                # Get the bit length of value
                my $number_func_node = ASTNode->new_func_node(ASTType::OP_NUMBER, [ASTNode->new_value_node($concat_bit_len)]);
                my $shift_left_node = ASTNode->new_func_node(ASTType::OP_SHIFT_LEFT, [$concat_id_node, $number_func_node]);
                my $concat_node;
                if ($concat_bit_num != 0) {
                    $concat_node = ASTNode->new_func_node(ASTType::OP_ADD, [$shift_left_node, ASTNode->new_value_node($concat_bit_num)]);
                }
                else {
                    $concat_node = $shift_left_node;
                }
                return $concat_node;
            }
            # to_bits converts number to bits
            # In ROSE, there is no difference, they are all integers
            # Thus, we ignore to_bits
            elsif ($function_name eq "to_bits") {
                my ($id_ast, $exp_ast) = @{$exps_ast};
                return $self->do_exp($exp_ast, $curr_set);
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
                my $id = $self->do_exp($id_ast, $curr_set);
                return ASTNode->new_func_node(ASTType::OP_READ_REG, [$id]);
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
            elsif ($function_name eq "vmem_write") {
                my $id = $exps_ast->[3]->{"E_id"}->[0]->{"Id"};
                return ASTNode->new_func_node(ASTType::OP_VMEM_WRITE, [$id]);
            }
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
            # The remaining functions contains error checking
            # The error checking nodes will be removed in print_ast
            elsif ($function_name eq "ext_control_check_pc") {
                my ($target_ast) = @{$exps_ast};
                my $target_node = $self->do_exp($target_ast, $curr_set);
                my $result_node = ASTNode->new_func_node(ASTType::OP_ERROR_HANDLE, [$target_node]);
                $result_node->append_attribute("Ok", "Ext_ControlAddr_OK");
                $result_node->append_attribute("Error", "Ext_ControlAddr_Error");
                return $result_node;
            }
            elsif ($function_name eq "ext_data_get_addr") {
                my ($target_ast) = @{$exps_ast};
                my $target_node = $self->do_exp($target_ast, $curr_set);
                my $result_node = ASTNode->new_func_node(ASTType::OP_ERROR_HANDLE, [$target_node]);
                $result_node->append_attribute("Ok", "Ext_DataAddr_Error");
                $result_node->append_attribute("Error", "Ext_DataAddr_OK");
                return $result_node;
            }
            # check_misalign only check errors and return if failed
            # so it can be ignored
            elsif ($function_name eq "check_misaligned") {
                return ASTNode::new_null_node();
            }
            elsif ($function_name eq "translateAddr") {
                my ($vaddr_ast, $data_ast) = @{$exps_ast};
                my $vaddr_id = $self->do_exp($vaddr_ast, $curr_set);
                my $data_id = $self->do_exp($data_ast, $curr_set);
                my $result_node = ASTNode->new_func_node(ASTType::OP_ERROR_HANDLE, [$vaddr_id, $data_id]);
                $result_node->append_attribute("Ok", "Ok");
                $result_node->append_attribute("Error", "Err");
                return $result_node;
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
        if ($id eq "op") {
            @match_list_node = map {
                my ($key, $value) = $self->do_pexp($_, $curr_set);
                ASTNode->new_match_op_node($key, $value);
            } @$match_list_ast;
        }
        elsif (exists $id_ast->{"E_app"}) {
            my $app_node = $id_ast->{"E_app"};
            my $func = $app_node->[0]->{"Id"};
            if ($func eq "vmem_read") {
                # offset and width are already handled by capstone
                my $source = $app_node->[1]->[0]->{"E_id"}->[0]->{"Id"};
                my $target = $app_node->[1]->[3]->{"E_app"}->[1]->[0]->{"E_id"}->[0]->{"Id"};
                my $mem_read_node = ASTNode->new_mem_read_node($source, $target);
                my $target_node = ASTNode->new_id_node($target);
                my $result_node = ASTNode->new_assign_node($target_node, $mem_read_node);
                # look for Ok pattern and ignore Err pattern
                my @ok_node = grep {
                    $_->{"Pat_exp"}->[0]->{"P_app"}->[0]->{"Id"} eq "Ok"
                } @$match_list_ast;

                # construct the assignment node that assign the value in Ok
                my $alias = $ok_node[0]->{"Pat_exp"}->[0]->{"P_app"}->[1]->[0];
                # We only deal with Ok(var), which has P_id in this case
                # Ignore Ok(...), which has P_wild in this case
                if (exists $alias->{"P_id"}) {
                    my $alias_source_node = $target_node;
                    my $alias_target_id = $alias->{"P_id"}->[0]->{"Id"};
                    my $alias_target_node = ASTNode->new_id_node($alias_target_id);
                    my $assign_node = ASTNode->new_assign_node($alias_target_node, $alias_source_node);
                    $result_node->append_sibling($assign_node);
                }

                # construct the block node in Ok
                my $next_ast = $ok_node[0]->{"Pat_exp"}->[1];
                my $next_node = $self->do_exp($next_ast, $curr_set);
                $result_node->append_sibling($next_node);
                return $result_node;
            }
            elsif ($func eq "vmem_write") {
                my $source = $app_node->[1]->[0]->{"E_id"}->[0]->{"Id"};
                my $write_data = $app_node->[1]->[3]->{"E_id"}->[0]->{"Id"};
                my $target = $app_node->[1]->[4]->{"E_app"}->[1]->[0]->{"E_id"}->[0]->{"Id"};
                my $mem_write_node = ASTNode->new_mem_write_node($source, $target, $write_data);
                my $target_node = ASTNode->new_id_node($target);
                my $result_node = ASTNode->new_assign_node($target_node, $mem_write_node);
                # look for Ok pattern and ignore Err pattern
                my @ok_node = grep {
                    $_->{"Pat_exp"}->[0]->{"P_app"}->[0]->{"Id"} eq "Ok"
                } @$match_list_ast;

                # construct the assignment node that assign the value in Ok
                my $alias = $ok_node[0]->{"Pat_exp"}->[0]->{"P_app"}->[1]->[0];
                # We only deal with Ok(var), which has P_id in this case
                # Ignore Ok(...), which has P_wild in this case
                if (exists $alias->{"P_id"}) {
                    my $alias_source_node = $target_node;
                    my $alias_target_id = $alias->{"P_id"}->[0]->{"Id"};
                    my $alias_target_node = ASTNode->new_id_node($alias_target_id);
                    my $assign_node = ASTNode->new_assign_node($alias_target_node, $alias_source_node);
                    $result_node->append_sibling($assign_node);
                }

                # construct the block node in Ok
                my $next_ast = $ok_node[0]->{"Pat_exp"}->[1];
                my $next_node = $self->do_exp($next_ast, $curr_set);
                $result_node->append_sibling($next_node);
                return $result_node;
            }
        }
        else {
            die "Fatal error: this match statement has no direct mapping to ROSE";
            exit 1;
        }
        return ASTNode->new_match_node($id, \@match_list_node);
    }
    elsif (exists $ast->{"E_if"}) {
        # Important: We only deal with (if ... then ... else ...)
        # We don't deal with if-then-else blocks because they do not match to ROSE
        my ($cond_ast, $if_ast, $then_ast) = @{$ast->{"E_if"}};
        my $cond_node = $self->do_exp($cond_ast, $curr_set);
        my $if_node = $self->do_exp($if_ast, $curr_set);
        my $then_node = $self->do_exp($then_ast, $curr_set);

        return ASTNode->new_func_node(ASTType::OP_IF_THEN_ELSE, [$cond_node, $if_node, $then_node]);
    }
    elsif (exists $ast->{"E_id"}) {
        my ($id_ast) = @{$ast->{"E_id"}};
        my $id = $id_ast->{"Id"};
        # Ignore RETIRE_SUCCESS and RETIRE_FAIL
        if ($id eq "RETIRE_SUCCESS" || $id eq "RETIRE_FAIL") {
            return ASTNode->new_null_node();
        }
        # Remove invalid identifiers that are valid in SAIL
        $id =~ s/'/_/g;
        # immediates need to be read in ROSE
        if ($id =~ /^(imm|shamt)$/) {
            # d->read($id, XLENBITS, 0)
            return ASTNode->new_func_node(ASTType::OP_READ_IMM, [ASTNode->new_id_node($id)]);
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
    elsif (exists $ast->{"E_assert"}) {
        # ignore all asserts
        return ASTNode->new_null_node();
    }
    return ASTNode->new_null_node();
}

1;
