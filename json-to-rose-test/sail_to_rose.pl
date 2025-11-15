#!/usr/bin/env perl

use strict;
use warnings;

use JSON;
use File::Slurp;
use Set::Scalar;
use Data::Dumper;
use Carp::Assert;
use FindBin;

use lib "$FindBin::Bin";
use ArgXlat;
use ASTNode;
use ASTType;

my $riscv_ast_json_file = "sail_semantics.json";
my $riscv_ast_json_str = read_file($riscv_ast_json_file);
my $riscv_ast_json = decode_json($riscv_ast_json_str);
my $riscv_ast = $riscv_ast_json->{"ast"};
#
# Curret processing instruction subset
#
my $curr_set;

#
# We are interested in the following riscv instruction subsets
#
my $riscv_subsets = Set::Scalar->new(
    "UTYPE",
    "JAL",
    "BTYPE",
    "ITYPE",
    "SHIFTIOP",
    "RTYPE",
    "LOAD",
    "STORE",
    "ADDIW",
    "RTYPEW",
    "SHIFTIWOP",
    "LOADRES",
    "STORECON",
    "AMO",
    "C_NOP",
    "C_ADDI4SPN",
    "C_LW",
    "C_LD",
    "C_SW",
    "C_SD",
    "C_ADDI",
    "C_JAL",
    "C_ADDIW",
    "C_LI",
    "C_ADDI16SP",
    "C_LUI",
    "C_SRLI",
    "C_SRAI",
    "C_ANDI",
    "C_SUB",
    "C_XOR",
    "C_OR",
    "C_AND",
    "C_SUBW",
    "C_ADDW",
    "C_J",
    "C_BEQZ",
    "C_BNEZ",
    "C_SLLI",
    "C_LWSP",
    "C_LDSP",
    "C_SWSP",
    "C_SDSP",
    "C_JR",
    "C_JALR",
    "C_MV",
    "C_ADD",
    );

#
# instruction "execute" functions
#
foreach my $def (@$riscv_ast) {
    if (exists $def->{"DEF_fundef"}) {
        my $functions = $def->{"DEF_fundef"}->{"FD_function"}->[2];
        foreach my $function (@$functions) {
            my $function_list = $function->{"FCL_funcl"};
            my $function_name = $function_list->[0]->{"Id"} // "";

            # We only care about "execute" functions
            next unless $function_name eq "execute";

            my $function_exp = $function_list->[1]->{"Pat_exp"};
            my ($function_head, $function_body) = @$function_exp;

            # Parse function head
            my $function_id_name = $function_head->{"P_app"}[0]->{"Id"} // "";

            next unless $riscv_subsets->has($function_id_name);

            $curr_set = $function_id_name;

            my $function_args = $function_head->{"P_app"}[1]->[0]->{"P_tuple"}->[0];

            print "struct IP_$curr_set : P {\n";
            print " " x 4 . "void p(D d, Ops ops, I insn, A args, B raw) {\n";

            # Generate ROSE C++ definition code
            if ($curr_set =~ /^LOAD$/) {
                print " " x 8 . "SgAsmExpression *rd = args[0];\n";
                print " " x 8 . "enum Riscv64InstructionKind op = insn->get_kind();\n";
                print " " x 8 . "BaseSemantics::SValuePtr read_addr = d->effectiveAddress(args[1]);\n";
                print_load_rose_code();

                # For Read / Write instructions, instruction width and signness is not defined in SAIL
                # So we generate them statically
            }
            elsif ($curr_set =~ /^STORE$/) {
                print " " x 8 . "SgAsmExpression *rs2 = args[0];\n";
                print " " x 8 . "enum Riscv64InstructionKind op = insn->get_kind();\n";
                print " " x 8 . "BaseSemantics::SValuePtr write_addr = d->effectiveAddress(args[1]);\n";
                print_store_rose_code();
            }
            elsif ($curr_set =~ /^C_.*$/) {
                my $implicit_regs = Set::Scalar->new();
                foreach my $new_arg (@{$ArgXlat::c_insn_new_arg{$curr_set}}) {
                    if (($new_arg->{"kind"} // "index") eq "fixed") {
                        my $reg_idx = $new_arg->{"reg"} // -1;
                        print " " x 8 . "SgAsmDirectRegisterExpression dre$reg_idx\{d->findRegister(\"x$reg_idx\", XLENBITS)\};\n";
                        $implicit_regs->insert($reg_idx);
                    }
                }
                my $new_args = join(", ", map {
                    if ($_->{"type"} // "index" eq "fixed") {
                        "dre" . $_->{"reg"} // 0;
                    }
                    else {
                        "args[" . ($_->{"index"} // 0) . "]";
                    }
                } @{$ArgXlat::c_insn_new_arg{$curr_set}});
                print " " x 8 . "SgAsmExpressionPtrList new_args{$new_args};\n";
            }
            else {
                foreach my $function_arg (@$function_args) {
                    my $arg_id = $function_arg->{"P_id"}->[0]->{"Id"};
                    my $arg_idx = $ArgXlat::sail_rose_args_map{$curr_set}->{$arg_id};
                    print " " x 8 . "SgAsmExpression *$arg_id = args[$arg_idx];\n" if $arg_id =~ /(imm|rs\d*|rd|shamt)/;
                }
                if ($curr_set =~ /^LOADRES|STORECON|AMO$/) {
                    print " " x 8 . "size_t width_bytes = lrsc_width_str(insn);\n" 
                }
                if ($curr_set =~ /^LOADRES$/) {
                    print " " x 8 . "BaseSemantics::SValuePtr read_addr = d->effectiveAddress(rs1);\n" 
                }
                if ($curr_set =~ /^STORECON$/) {
                    print " " x 8 . "BaseSemantics::SValuePtr write_addr = d->effectiveAddress(rs1);\n" 
                }
                if ($curr_set =~ /^AMO$/) {
                    print " " x 8 . "bool is_unsigned = amo_signed_str(insn);\n" ;
                    print " " x 8 . "BaseSemantics::SValuePtr addr = d->effectiveAddress(rs1);\n";
                    print " " x 8 . "BaseSemantics::SValuePtr read_addr = addr;\n";
                    print " " x 8 . "BaseSemantics::SValuePtr write_addr = addr;\n";
                }
                print " " x 8 . "enum Riscv64InstructionKind op = insn->get_kind();\n";
            }

            # Parse function body
            # Generate ROSE C++ code

            # Ignore NOP instructions
            if ($curr_set !~ /^C_NOP$/) {
                my $function_body_rose = do_exp($function_body);
                print $function_body_rose;
            }
            print " " x 4 . "}\n";
            print "};\n\n";
        }
    }
}

sub do_pat {
    my ($ast) = @_;
    if (exists $ast->{"P_typ"}) {
        # Ignore type annotation
        my (undef, $p_id) = @{$ast->{"P_typ"}};
        return ASTNode->new(type => ASTType::EXP_VAR, value => $p_id);
    }
    elsif (exists $ast->{"P_id"}) {
        my $p_id = $ast->{"P_id"}->[0]->{"Id"};
        return ASTNode->new(type => ASTType::EXP_VAR, value => $p_id);
    }
    elsif (exists $ast->{"P_var"}) {
        my $p_id = $ast->{"P_var"}->[0]->{"P_id"}->[0]->{"Id"};
        return ASTNode->new(type => ASTType::EXP_VAR, value => $p_id);
    }
    elsif (exists $ast->{"P_app"}) {
        my $app = $ast->{"P_app"};
        my $id = $app->[0]->{"Id"};
        my $args = map {do_pat($_)} @{$app->[1]};
        return ASTNode->new(type => ASTType::EXP_FUNC, value => $id, children => $args);
    }
    elsif (exists $ast->{"P_tuple"}) {
        my $tuple = $ast->{"P_tuple"}->[0];
        my $tuple_elem = map {do_pat($_)} @$tuple;
        return ASTNode->new(type => ASTType::EXP_TUPLE, children => $tuple_elem);
    }
    elsif (exists $ast->{"P_wild"}) {
        return ASTNode->new(type => ASTType::EXP_WILD);
    }
}

sub do_pexp {
    my ($ast) = @_;
    if (exists $ast->{"Pat_exp"}) {
        my ($key_ast, $val_ast) = @{$ast->{"Pat_exp"}};
        return (do_pat($key_ast), do_exp($val_ast));
    }
}

sub do_letbind {
    my ($ast) = @_;
    my ($pat_ast, $exp_ast) = @{$ast->{"LB_val"}};

    # Ignore redundant assignments in C-extensions
    if ($curr_set =~ /^C_.*$/) {
        return ASTNode->new_null_node();
    }
    # Ignore type-level variable binding
    if (exists $pat_ast->{"P_var"}->[1]->{"TP_var"}) {
        return ASTNode->new_null_node();
    }

    my $id = do_pat($pat_ast);
    my $exp = do_exp($exp_ast);
    if ($id->{type} == ASTType::NULL || $exp->{type} == ASTType::NULL) {
        return ASTNode->new_null_node();
    }
    my $let_node = ASTNode->new(type => ASTType::EXP_ASSIGN, value => $id);
    $let_node->append_child($exp);
    return $let_node;
    #my $rose_code = " " x 8 . "BaseSemantics::SValuePtr $id";
    #if (exists $exp_ast->{"E_match"}) {
    #    # the placeholder for E_match will be "<match>"
    #    $exp =~ s/<match>/$id/gm;
    #    $rose_code = "$rose_code;\n$exp";
    #}
    #elsif ($rose_code ne "" && $exp ne "") {
    #    $rose_code = "$rose_code = $exp";
    #}
    #else {
    #    $rose_code = "";
    #}
    #return $rose_code;
}

sub do_exp {
    my ($ast) = @_;
    if (exists $ast->{"E_block"}) {
        my ($exps_ast) = @{$ast->{"E_block"}};
        my $asts = map { do_exp($_); } @$exps_ast;
        return ASTNode->new(type => ASTType::EXP_BLOCK, children => $asts);
        #return join("\n", map {
        #    # Ignore RETIRE_SUCCESS and RETIRE_FAIL
        #    my $code = do_exp($_) // "";
        #    $code if $code !~ /^RETIRE_(SUCCESS|FAIL)$/;
        #} @$exps_ast);
    }
    elsif (exists $ast->{"E_let"}) {
        my ($letbind_ast, $exp_ast) = @{$ast->{"E_let"}};
        my $let_node = do_letbind($letbind_ast);
        my $next_node = do_exp($exp_ast);
        if (ASTNode->is_null_node($let_node)) {
            return $next_node;
        }
        if (ASTNode->is_null_node($next_node)) {
            return $let_node;
        }
        $let_node->append_sibling($next_node);
        return $let_node;
        #return $rose_code ? ($next_code ? "$rose_code;\n$next_code" : $rose_code) : $next_code;
    }
    elsif (exists $ast->{"E_app"}) {
        my ($id_ast, $exps_ast) = @{$ast->{"E_app"}};
        if (exists $id_ast->{"Id"}) {
            my $function_name = $id_ast->{"Id"};
            if ($function_name eq "sign_extend") {
                my ($se_num_ast, $se_exp_ast) = @{$exps_ast};
                my $func_node = ASTNode->new(type => ASTType::EXP_FUNC, value => ASTType::OP_SIGN_EXTEND);
                $func_node->append_child(do_exp($se_num_node));
                $func_node->append_child(do_exp($se_exp_node));
                return $func_node;
                #return "d->SignExtend($se_exp, $se_num)";
            }
            elsif ($function_name eq "bitvector_concat") {
                # We use shift instead of concat
                my ($concat_id_ast, $concat_bit_ast) = @{$exps_ast};
                my $concat_id_node = do_exp($concat_id_ast);
                my $concat_bit_hex_node = do_exp($concat_bit_ast);
                #my $rose_code = "";
                # If the shift length is a scalar, apply ops->shiftLeft and ops->add
                my $concat_bit_hex = $concat_bit_hex_node->{value};
                if ($concat_bit_hex =~ /^0x[0-9a-fA-F]+/) {
                    $concat_bit_hex =~ s/0x//g;
                    my $concat_bit_len = length($concat_bit_hex) * 4;
                    my $concat_bit_num = sprintf("%b", $concat_bit_hex);

                    my $rose_tr_concat = rose_tr($concat_id);
                    my $rose_number_concat_bit_len = rose_number($concat_bit_len);
                    $rose_code = "ops->shiftLeft($rose_tr_concat, $rose_number_concat_bit_len)";
                    if ($concat_bit_num != 0) {
                        my $rose_number_concat_bit_num = rose_number($concat_bit_num);
                        $rose_code = "ops->add($rose_code, $rose_number_concat_bit_num)";
                    }
                }
                # Otherwise, apply regular ops->concat
                else {
                    $rose_code = "ops->concat($concat_id_ast, $concat_bit_ast)";
                }
                return $rose_code;
            }
            # Arithmetics, boolean logic operators, comparison operators, and sign/zero extensions
            elsif ($function_name eq "zero_extend") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "d->ZeroExtend($exp2, $exp1)";
            }
            elsif ($function_name eq "sign_extend") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "d->SignExtend($exp2, $exp1)";
            }
            elsif ($function_name eq "extend_value") {
                my ($is_unsigned_ast, $result) = @{$exps_ast};
                my $is_unsigned = do_exp($is_unsigned_ast);
                my $res = do_exp($result);
                return "($is_unsigned ? d->SignExtend($res, XLENBITS) : d->ZeroExtend($res, XLENBITS))";
            }
            elsif ($function_name eq "subrange_bits") {
                my ($exp1_ast, $exp2_ast, $exp3_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                my $exp3 = do_exp($exp3_ast);
                return "ops->extract($exp1, $exp3, $exp2)";
            }
            elsif ($function_name eq "add_bits") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->add($exp1, $exp2)";
            }
            elsif ($function_name eq "sub_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->subtract($exp1, $exp2)";
            }
            elsif ($function_name eq "shift_bits_left") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->shiftLeft($exp1, $exp2)";
            }
            elsif ($function_name eq "shift_bits_right") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);

                return "ops->shiftRight($exp1, $exp2)";
            }
            elsif ($function_name eq "shift_bits_right_arith") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);

                return "ops->shiftRightArithmetic($exp1, $exp2)";
            }
            elsif ($function_name =~ /shift_right_arith(32|64)/) {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);

                return "ops->shiftRightArithmetic($exp1, $exp2)";
            }
            elsif ($function_name eq "and_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);

                return "ops->and_($exp1, $exp2)";
            }
            elsif ($function_name eq "or_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);

                return "ops->or_($exp1, $exp2)";
            }
            elsif ($function_name eq "xor_vec") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);

                return "ops->xor_($exp1, $exp2)";
            }
            elsif ($function_name eq "bool_to_bits") {
                # In C, bool is the same as int, so do nothing
                my ($exp_ast) = @{$exps_ast};
                return do_exp($exp_ast);
            }
            elsif ($function_name eq "eq_bits") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->isEqual($exp1, $exp2)";
            }
            elsif ($function_name eq "neq_bits") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->isNotEqual($exp1, $exp2)";
            }
            elsif ($function_name eq "add_atom") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "($exp1 + $exp2)";
            }
            elsif ($function_name eq "sub_atom") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "($exp1 - $exp2)";
            }
            # Program counter related functions
            elsif ($function_name eq "get_arch_pc") {
                return "d->readRegister(d->REG_PC)";
            }
            elsif ($function_name eq "get_next_pc") {
                return "ops->add(d->readRegister(d->REG_PC), ops->number_(XLENBITS, insn->get_size()))"
            }
            elsif ($function_name eq "set_next_pc") {
                my ($id_ast) = @{$exps_ast};
                my $target = do_exp($id_ast);
                return " " x 8 . "d->BranchTo($target);";
            }
            # Register read/write functions
            elsif ($function_name eq "rX_bits") {
                my ($id_ast) = @{$exps_ast};
                my $id = do_exp($id_ast);
                return "d->read($id, XLENBITS, 0)";
            }
            elsif ($function_name eq "wX_bits") {
                my ($id_ast, $exp_ast) = @{$exps_ast};
                my $id = do_exp($id_ast);
                my $exp = do_exp($exp_ast);

                my $rose_id = $id;
                my $rose_exp = $exp;

                my $rose_code = "";
                if (exists $exp_ast->{"E_match"}) {
                    # Handle case where we need to write a switch statement
                    my $tmp_var = "result";
                    $rose_exp =~ s/<match>/$tmp_var/g;

                    $rose_code .= " " x 8 . "BaseSemantics::SValuePtr $tmp_var;\n";
                    $rose_code .= $rose_exp . "\n";
                    $rose_exp = $tmp_var;
                }
                $rose_code .= " " x 8 . "d->write($rose_id, $rose_exp);";
                return $rose_code;
            }
            # Memory functions
            elsif ($function_name eq "vmem_read" ||
                $function_name eq "mem_read") {
                return "%mem_read%";
            }
            elsif ($function_name eq "vmem_write") {
                my $id = $exps_ast->[3]->{"E_id"}->[0]->{"Id"};
                return "%vmem_write($id)%";
            }
            elsif ($function_name eq "mem_write_value") {
                my $id = $exps_ast->[0]->{"E_id"}->[0]->{"Id"};
                return "%mem_write_value%";
            }
            elsif ($function_name eq "mem_write_ea") {
                return "%mem_write_ea%";
            }
            # Ignore to_bits
            elsif ($function_name eq "to_bits") {
                my ($id_ast, $exp_ast) = @{$exps_ast};
                my $exp = do_exp($exp_ast);
                return $exp;
            }
            # Ignore bits_of_virtaddr
            # Treat this function as though nothing happened
            elsif ($function_name eq "bits_of_virtaddr") {
                my ($id_ast) = @{$exps_ast};
                my $id = do_exp($id_ast);
                return $id;
            }


            # The remaining functions cannot be mapped to ROSE directly.
            # They should be handled by their parent node
            # We use  %.*% to indicate that these functions should be handled by their parent
            elsif ($function_name eq "ext_control_check_pc") {
                my ($target_ast) = @{$exps_ast};
                my $target_id = do_exp($target_ast);
                return "%ext_control_check_pc%($target_id)";
            }
            elsif ($function_name eq "ext_data_get_addr") {
                my ($target_ast) = @{$exps_ast};
                my $target_id = do_exp($target_ast);
                return "%ext_data_get_addr%($target_id)";
            }
            elsif ($function_name eq "check_misaligned") {
                my ($vaddr_ast, $width_ast) = @{$exps_ast};
                my $vaddr_id = do_exp($vaddr_ast);
                my $width_id = do_exp($width_ast);
                return "%check_misaligned%($vaddr_id,$width_id)";
            }
            elsif ($function_name eq "translateAddr") {
                my ($vaddr_ast, $data_ast) = @{$exps_ast};
                my $vaddr_id = do_exp($vaddr_ast);
                my $data_id = do_exp($data_ast);
                return "%translateAddr%($vaddr_id,$data_id)";
            }
            elsif ($function_name eq "Read") {
                my ($data_ast) = @{$exps_ast};
                my $data_id = do_exp($data_ast);
                return "%Read%($data_id);";
            }
            elsif ($function_name eq "MemValue") {
                my ($result_ast) = @{$exps_ast};
                my $result_id = do_exp($result_ast);
                return "%MemValue%($result_id);";
            }
            elsif ($function_name eq "MemException") {
                my ($e_ast) = @{$exps_ast};
                my $e_id = do_exp($e_ast);
                return "%MemException%($e_id);";
            }
            elsif ($function_name =~ /mem_(read|write_ea|write_value)/) {
                return "%$function_name%";
            }
            # For cext instructions, they are mapped to the corresponding base instruction.
            # Thus, we should hunt for their corresponding `execute` functions
            elsif ($function_name eq "execute" && $curr_set =~ /^C_.*$/) {
                my ($exp) = @{$exps_ast};
                my $conv_type = $exp->{"E_app"}->[0]->{"Id"};
                my $conv_insn_index = $ArgXlat::c_insn_new_insn{$curr_set};
                my $conv_args_tuple = $exp->{"E_app"}->[1]->[0]->{"E_tuple"};
                my $conv_insn = $conv_insn_index != -1
                    ? $conv_args_tuple->[0]->[$conv_insn_index]->{"E_id"}->[0]->{"Id"}
                    : $conv_type;
                $conv_insn = $conv_insn =~ /^RISCV_(.*)$/ ? $1 : $conv_insn;
                if ($conv_insn =~ /^LOAD$/) {
                    my $is_unsigned = ($conv_args_tuple->[0]->[3]->{"E_lit"}->[0]) eq "L_true";
                    my $width_bytes = $conv_args_tuple->[0]->[4]->{"E_lit"}->[0]->{"L_num"};
                    if (!$is_unsigned) {
                        if ($width_bytes == "1") {
                            $conv_insn = "LB";
                        }
                        elsif ($width_bytes eq "2") {
                            $conv_insn = "LH";
                        }
                        elsif ($width_bytes eq "4") {
                            $conv_insn = "LW";
                        }
                        elsif ($width_bytes eq "8") {
                            $conv_insn = "LD";
                        }
                    }
                    else {
                        if ($width_bytes eq "1") {
                            $conv_insn = "LBU";
                        }
                        elsif ($width_bytes eq "2") {
                            $conv_insn = "LHU";
                        }
                        elsif ($width_bytes eq "4") {
                            $conv_insn = "LWU";
                        }
                    }
                }
                elsif ($conv_insn =~ /STORE/) {
                    my $width_bytes = $conv_args_tuple->[0]->[3]->{"E_lit"}->[0]->{"L_num"};
                    if ($width_bytes eq "1") {
                        $conv_insn = "SB";
                    }
                    elsif ($width_bytes eq "2") {
                        $conv_insn = "SH";
                    }
                    elsif ($width_bytes eq "4") {
                        $conv_insn = "SW";
                    }
                    elsif ($width_bytes eq "8") {
                        $conv_insn = "SD";
                    }
                }
                $conv_insn = lc($conv_insn) =~ tr/./_/r;
                my $orig_insn_mnemonic = "\"$conv_insn\"";
                my $orig_rose_insn = "rose_riscv64_op_$conv_insn";

                my $rose_code = " " x 8 . "SgAsmRiscv64Instruction new_insn{0, $orig_insn_mnemonic, $orig_rose_insn};\n";
                $rose_code .= " " x 8 . "auto conv = Riscv64::IP_$conv_type\{\};\n";
                $rose_code .= " " x 8 . "conv.p(d, ops, &new_insn, new_args, raw);\n";
                return $rose_code;
            }
            elsif ($riscv_subsets->has($function_name)) {
                return $function_name;
            }
        }
        # Operators, mostly comparison operators
        elsif (exists $id_ast->{"Operator"}) {
            my $operator = $id_ast->{"Operator"};
            if ($operator eq "<_s") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->isSignedLessThan($exp1, $exp2)";
            }
            elsif ($operator eq "<=_s") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->isSignedLessThanOrEqual($exp1, $exp2)";
            }
            elsif ($operator eq ">_s") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->isSignedGreaterThan($exp1, $exp2)";
            }
            elsif ($operator eq ">=_s") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->isSignedGreaterThanOrEqual($exp1, $exp2)";
            }
            elsif ($operator eq "<_u") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->isUnsignedLessThan($exp1, $exp2)";
            }
            elsif ($operator eq "<=_u") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->isUnsignedLessThanOrEqual($exp1, $exp2)";
            }
            elsif ($operator eq ">_u") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->isUnsignedGreaterThan($exp1, $exp2)";
            }
            elsif ($operator eq ">=_u") {
                my ($exp1_ast, $exp2_ast) = @{$exps_ast};
                my $exp1 = do_exp($exp1_ast);
                my $exp2 = do_exp($exp2_ast);
                return "ops->isUnsignedGreaterThanOrEqual($exp1, $exp2)";
            }
        }
    }
    elsif (exists $ast->{"E_match"}) {
        my ($id_ast, $match_list_ast) = @{$ast->{"E_match"}};
        my $id = do_exp($id_ast);
        # Special treatment if the current match operand is "op"
        # If we are matching op, we should turn for example LUI into rose_riscv64_op_lui
        if ($id eq "op") {
            my $rose_case_code = "";
            foreach my $match_ast (@$match_list_ast) {
                my ($key, $val) = do_pexp($match_ast);
                #if ($key =~ /^AMO\w+$/) {
                #    $key =~ s/(AMO\w+)/rose_riscv64_op_\L$1/l;
                #    $key =~ tr/./_/;
                #}
                #else {
                    $key = "rose_riscv64_op_\L$key";
                    $key =~ tr/./_/;
                #}
                if ($curr_set eq "AMO") {
                    # In Capstone, AQ and RL are treated as separate instructions
                    # Thus, we need to add all these cases back
                    $rose_case_code .= " " x 12 . "case ${key}_w:\n";
                    $rose_case_code .= " " x 12 . "case ${key}_w_aq:\n";
                    $rose_case_code .= " " x 12 . "case ${key}_w_aq_rl:\n";
                    $rose_case_code .= " " x 12 . "case ${key}_w_rl:\n";
                    $rose_case_code .= " " x 12 . "case ${key}_d:\n";
                    $rose_case_code .= " " x 12 . "case ${key}_d_aq:\n";
                    $rose_case_code .= " " x 12 . "case ${key}_d_aq_rl:\n";
                    $rose_case_code .= " " x 12 . "case ${key}_d_rl:\n";
                    $rose_case_code .= " " x 16 . "<match> = $val;\n";
                    $rose_case_code .= " " x 16 . "break;\n";
                }
                else {
                    $rose_case_code .= " " x 12 . "case $key:\n";
                    $rose_case_code .= " " x 16 . "<match> = $val;\n";
                    $rose_case_code .= " " x 16 . "break;\n";
                }
            }
            my $default_code = " " x 12 . "default:\n";
            $default_code .= " " x 16 . "assert(0 && \"Invalid RISC-V instruction kind\");\n";

            my $rose_code = " " x 8 . "switch ($id) {\n";
            $rose_code .= "$rose_case_code$default_code";
            $rose_code .= " " x 8 . "}";
            return $rose_code;
        }
        # Functions not handlable by do_exp
        elsif (my ($old_var) = ($id =~ /^%ext_control_check_pc%\((.*)\)$/)) {
            my $rose_case_code = "";
            foreach my $match_ast (@$match_list_ast) {
                my ($key, $val) = do_pexp($match_ast);

                # Ext_ControlAddr_Error/Ext_ControlAddr_OK pair
                if ($key =~ /Ext_ControlAddr_Error\((.*)\)/) {
                    # Ignore
                }
                elsif (my ($new_var) = ($key =~ /Ext_ControlAddr_OK\((.*)\)/)) {
                    return " " x 8 . $val;
                }
            }
        }
        elsif ($id =~ /^%ext_data_get_addr%\((.*)\)$/) {
            my $rose_case_code = "";
            foreach my $match_ast (@$match_list_ast) {
                my ($key, $val) = do_pexp($match_ast);
                if ($key =~ "Ext_DataAddr_Error(.*)") {
                    # Ignore
                }
                elsif ($key =~ "Ext_DataAddr_OK(.*)") {
                    return $val;
                }
            }
        }
        elsif ($id =~ /^%translateAddr%(.*)$/) {
            foreach my $match_ast (@$match_list_ast) {
                my ($key, $val) = do_pexp($match_ast);
                if ($key =~ "Err(.*)") {
                    # Ignore
                }
                elsif ($key =~ "Ok(.*)") {
                    return $val;
                }
            }
        }
        elsif ($id =~ /^%mem_read%$/) {
            my $rose_code = " " x 8 . "BaseSemantics::SValuePtr read_data = d->readMemory(read_addr, width_bytes);\n";
            foreach my $match_ast (@$match_list_ast) {
                my ($key, $val) = do_pexp($match_ast);
                if ($key =~ /^Ok\((.*)\)$/) {
                    $rose_code .= " " x 8 . "BaseSemantics::SValuePtr $1 = read_data\n";
                    $rose_code .= $val;
                    return $rose_code;
                }
            }
            return $rose_code;
        }
        elsif (my ($write_data) = ($id =~ /^%vmem_write\((.*)\)%$/)) {
            my $rose_code = "";
            foreach my $match_ast (@$match_list_ast) {
                my ($key, $val) = do_pexp($match_ast);
                if ($key =~ /^Ok\((.*)\)$/) {
                    $rose_code .= " " x 8 . "d->writeMemory(write_addr, width_bytes, $write_data);\n";
                    $rose_code .= $val;
                    return $rose_code;
                }
            }
            return $rose_code;
        }
        elsif ($id =~ /%mem_write_ea%/) {
            my $rose_code = "";
            foreach my $match_ast (@$match_list_ast) {
                my ($key, $val) = do_pexp($match_ast);
                if ($key =~ /^Ok\((.*)\)$/) {
                    $rose_code .= " " x 8 . "d->writeMemory(write_addr, width_bytes, write_data);\n";
                    $rose_code .= $val;
                    return $rose_code;
                }
            }
            return $rose_code;
        }
        elsif ($id =~ /%mem_write_value%/) {
            my $rose_code = "";
            foreach my $match_ast (@$match_list_ast) {
                my ($key, $val) = do_pexp($match_ast);
                if ($key =~ /^Ok\((.*)\)$/) {
                    $rose_code .= " " x 8 . "d->writeMemory(write_addr, width_bytes, write_data);\n";
                    $rose_code .= $val;
                    return $rose_code;
                }
            }
            return $rose_code;
        }
        elsif ($id =~ /^eares$/) {
            foreach my $match_ast (@$match_list_ast) {
                my ($key, $val) = do_pexp($match_ast);
                if ($key =~ "MemException(.*)") {
                    # Ignore
                }
                elsif ($key =~ "MemValue(.*)") {
                    return $val;
                }
            }
        }
    }
    elsif (exists $ast->{"E_if"}) {
        # Important: We only deal with (if ... then ... else ...)
        # We don't deal with if-then-else blocks because they do not match to ROSE
        my ($cond_ast, $if_ast, $then_ast) = @{$ast->{"E_if"}};
        my $cond_code = do_exp($cond_ast);
        my $if_code = do_exp($if_ast);
        my $then_code = do_exp($then_ast);

        return "ops->ite($cond_code, $if_code, $then_code)";
    }
    elsif (exists $ast->{"E_id"}) {
        my ($id_ast) = @{$ast->{"E_id"}};
        my $id = $id_ast->{"Id"};
        # Ignore RETIRE_SUCCESS and RETIRE_FAIL
        if ($id eq "RETIRE_SUCCESS" || $id eq "RETIRE_FAIL") {
            return ASTNode->new_null_node();
        }
        return rose_tr($id);
    }
    elsif (exists $ast->{"E_lit"}) {
        my ($lit_ast) = @{$ast->{"E_lit"}};
        if (exists $lit_ast->{"L_num"}) {
            return $lit_ast->{"L_num"};
        }
        elsif (exists $lit_ast->{"L_hex"}) {
            return "0x" . $lit_ast->{"L_hex"};
        }
    }
}

# Translate immediate and registers to d->read(...)

sub rose_tr {
    my ($id) = @_;
    # Remove invalid identifiers that are valid in SAIL
    $id =~ s/'/_/g;
    # immediates need to be read in ROSE
    if ($id =~ /^(imm|shamt)$/) {
        return "d->read($id, XLENBITS, 0)";
    }
    return $id;
}

sub rose_number {
    my ($id) = @_;
    # Translate scalar to ops->number_(...)
    return "ops->number_(XLENBITS, $id)";
}

sub print_load_rose_code {
    print  <<EOF
        size_t width_bytes;
        int is_unsigned;
        switch (insn->get_kind()) {
            case rose_riscv64_op_lb:
                width_bytes = 1;
                is_unsigned = 1;
                break;
            case rose_riscv64_op_lbu:
                width_bytes = 1;
                is_unsigned = 0;
                break;
            case rose_riscv64_op_lh:
                width_bytes = 2;
                is_unsigned = 1;
                break;
            case rose_riscv64_op_lhu:
                width_bytes = 2;
                is_unsigned = 0;
                break;
            case rose_riscv64_op_lw:
                width_bytes = 4;
                is_unsigned = 1;
                break;
            case rose_riscv64_op_lwu:
                width_bytes = 4;
                is_unsigned = 0;
                break;
            case rose_riscv64_op_ld:
                width_bytes = 8;
                is_unsigned = 1;
                break;
            default:
                assert(0 && "Invalid RISC-V instruction kind");
                break;
        }
EOF
}

sub print_store_rose_code {
    print  <<EOF
        size_t width_bytes;
        switch (insn->get_kind()) {
            case rose_riscv64_op_sb:
                width_bytes = 1;
                break;
            case rose_riscv64_op_sh:
                width_bytes = 2;
                break;
            case rose_riscv64_op_sw:
                width_bytes = 4;
                break;
            case rose_riscv64_op_sd:
                width_bytes = 8;
                break;
            default:
                assert(0 && "Invalid RISC-V instruction kind");
        }
EOF
}
