package PrintROSE;

use strict;
use warnings;
use Exporter 'import';

use lib "$FindBin::Bin";
use ArgXlat;
use ASTBuild;
use ASTNode;
use ParserConst qw(INDENT XLENBITS LOG2_XLENBITS TEMP_VAR IS_UNSIGNED_VAR WIDTH_BYTES_VAR);

use Data::Dumper;

sub rename_invalid_id {
    my ($id) = @_;
    $id =~ tr/'/_/;                
    $id =~ tr/./_/;                
    return $id;
}

sub print_func {
    my ($func_name, $func_args, $curr_set, $lookup, $indent_lvl) = @_;
    print $func_name;
    print "(";
    for my $i (0 .. $#$func_args) {
        print_ast($func_args->[$i], $curr_set, $lookup, $indent_lvl);
        print ", " if $i != $#$func_args;
    }
    print ")";
}

sub print_indent {
    my ($code, $indent_lvl) = @_;
    print " " x (INDENT * $indent_lvl) . $code;
}

sub print_declare {
    my ($var_name, $indent_lvl) = @_;
    $var_name = rename_invalid_id($var_name);
    print_indent("BaseSemantics::SValuePtr $var_name;\n", $indent_lvl);
}

sub print_declare_if_undeclared {
    my ($var_name, $lookup, $indent_lvl) = @_;
    if (!exists $lookup->{$var_name}) {
        print_declare($var_name, $indent_lvl);
    }
}

sub print_assign {
    my ($lhs_node, $rhs_node, $curr_set, $lookup, $indent_lvl) = @_;
    my $lhs = rename_invalid_id($lhs_node->{value});
    if (exists $lookup->{$lhs}) {
        print_indent("$lhs = ", $indent_lvl);
    }
    else {
        print_indent("BaseSemantics::SValuePtr $lhs = ", $indent_lvl);
    }
    print_ast($rhs_node, $curr_set, $lookup, $indent_lvl);
    print ";\n";
    $lookup->{$lhs} = { "var" => $lhs_node, "ref" => $rhs_node};
}

sub print_switch {
    my ($match, $result, $match_exprs, $curr_set, $lookup, $indent_lvl) = @_;
    my $match_var = $match->{value};
    my $result_var = $result->{value};
    if ($match_exprs->[0]->is_match_op_node()) {
        $match_var = "insn->get_kind()";
    }
    print_indent("switch ($match_var) {\n", $indent_lvl);
    for my $i (0 .. $#$match_exprs) {
        my $child_node = $match_exprs->[$i];
        if ($child_node->is_match_op_node()) {
            my $key = $child_node->{value}->{key}->{value};
            my $value = $child_node->{value}->{value};
            # change op to riscv64_rose_..._op
            $key = rename_invalid_id("rose_riscv64_op_\L$key");
            if ($curr_set eq "AMO") {                                        
                # In Capstone, AQ and RL are treated as separate instructions
                # Thus, we need to add all these cases back                  
                print_indent("case ${key}_w:\n", $indent_lvl + 1);
                print_indent("case ${key}_w_aq:\n", $indent_lvl + 1);
                print_indent("case ${key}_w_aq_rl:\n", $indent_lvl + 1);
                print_indent("case ${key}_w_rl:\n", $indent_lvl + 1);
                print_indent("case ${key}_d:\n", $indent_lvl + 1);
                print_indent("case ${key}_d_aq:\n", $indent_lvl + 1);
                print_indent("case ${key}_d_aq_rl:\n", $indent_lvl + 1);
                print_indent("case ${key}_d_rl:\n", $indent_lvl + 1);
            }
            else {
                print_indent("case $key:\n", $indent_lvl + 1);
            }
            $result_var = rename_invalid_id($result_var);
            print_indent($result_var, $indent_lvl + 2);
            print " = ";
            print_ast($value, $curr_set, $lookup, $indent_lvl + 1);
            print ";\n";
            print_indent("break;\n", $indent_lvl + 2);
        }
    }
    print_indent("default:\n", $indent_lvl + 1);
    print_indent("assert(0 && \"Invalid RISC-V instruction kind\");\n", $indent_lvl + 2);
    print_indent("break;\n", $indent_lvl + 2);
    print_indent("}\n", $indent_lvl);
    $lookup->{$result_var} = { var => $result, ref => $match_exprs };
}

sub print_mul_op {
    my ($lhs, $rhs, $lhs_cond, $rhs_cond, $curr_set, $lookup, $indent_lvl) = @_;
    if (!$lhs_cond->is_num_node() && !$rhs_cond->is_num_node()) {
        print "\n";
        # Signed x Signed
        print_indent("", $indent_lvl + 1);
        print "((";
        print_ast($lhs_cond, $curr_set, $lookup, $indent_lvl + 1);
        print ") && (";
        print_ast($rhs_cond, $curr_set, $lookup, $indent_lvl + 1);
        print "))\n";
        print_indent("? (", $indent_lvl + 2);
        print_func("ops->signedMultiply", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        print ")\n";

        # Signed x Unigned
        print_indent("", $indent_lvl + 1);
        print ": ((";
        print_ast($lhs_cond, $curr_set, $lookup, $indent_lvl + 1);
        print ") && !(";
        print_ast($rhs_cond, $curr_set, $lookup, $indent_lvl + 1);
        print "))\n";
        print_indent("? (", $indent_lvl + 2);
        print_func("ops->signedUnsignedMultiply", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        print ")\n";

        # Signed x Unigned
        print_indent("", $indent_lvl + 1);
        print ": (!(";
        print_ast($lhs_cond, $curr_set, $lookup, $indent_lvl + 1);
        print ") && (";
        print_ast($rhs_cond, $curr_set, $lookup, $indent_lvl + 1);
        print "))\n";
        print_indent("? (", $indent_lvl + 2);
        print_func("ops->signedUnsignedMultiply", [$rhs, $lhs], $curr_set, $lookup, $indent_lvl);
        print ")\n";

        # Unsigned x Unigned
        print_indent("", $indent_lvl + 1);
        print ": (";
        print_func("ops->UnsignedMultiply", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        print ")";
    }
    elsif (!$lhs_cond->is_num_node()) {
        my $rhs_signedness = $rhs_cond->{value};

        print "\n";

        print_indent("", $indent_lvl + 1);
        print "(";
        print_ast($lhs_cond, $curr_set, $lookup, $indent_lvl + 1);
        print ")\n";
        print_indent("? (", $indent_lvl + 2);
        if ($rhs_signedness) {
            # Signed x Signed
            print_func("ops->signedMultiply", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
        else {
            # Signed x Unsigned
            print_func("ops->signedUnsignedMultiply", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
        print ")\n";

        print_indent("", $indent_lvl + 2);
        print ": (";
        if ($rhs_signedness) {
            # Unsigned x Signed
            print_func("ops->signedUnsignedMultiply", [$rhs, $lhs], $curr_set, $lookup, $indent_lvl);
        }
        else {
            # Unsigned x Unsigned
            print_func("ops->unsignedMultiply", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
        print ")";
    }
    elsif (!$rhs_cond->is_num_node()) {
        my $lhs_signedness = $lhs_cond->{value};

        print "\n";

        print_indent("", $indent_lvl + 1);
        print "(";
        print_ast($rhs_cond, $curr_set, $lookup, $indent_lvl + 1);
        print ")\n";
        print_indent("? (", $indent_lvl + 2);
        if ($lhs_signedness) {
            # Signed x Signed
            print_func("ops->signedMultiply", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
        else {
            # Unsigned x Signed
            print_func("ops->signedUnsignedMultiply", [$rhs, $lhs], $curr_set, $lookup, $indent_lvl);
        }
        print ")\n";

        print_indent("", $indent_lvl + 2);
        print ": (";
        if ($lhs_signedness) {
            # Signed x Unsigned
            print_func("ops->signedUnsignedMultiply", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
        else {
            # Unsigned x Unsigned
            print_func("ops->unsignedMultiply", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
        print ")";
    }
    else {
        my $lhs_signedness = $lhs_cond->{value};
        my $rhs_signedness = $rhs_cond->{value};
        if ($lhs_signedness && $rhs_signedness) {
            # Signed x Signed
            print_func("ops->signedMultiply", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
        elsif ($lhs_signedness && !$rhs_signedness) {
            # Signed x Unsigned
            print_func("ops->signedUnsignedMultiply", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
        elsif (!$lhs_signedness && $rhs_signedness) {
            # Unsigned x Signed
            print_func("ops->signedUnsignedMultiply", [$rhs, $lhs], $curr_set, $lookup, $indent_lvl);
        }
        else {
            # Unsigned x Unsigned
            print_func("ops->unsignedMultiply", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
    }
}

sub print_div_quot_op {
    my ($lhs, $rhs, $cond, $curr_set, $lookup, $indent_lvl) = @_;
    if (!$cond->is_num_node()) {
        print "(";
        print_ast($cond, $curr_set, $lookup, $indent_lvl + 1);
        print ") ? (";
        # Signed x Signed
        print_func("ops->signedDivide", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        print ") : (";
        # Unsigned x Unsigned
        print_func("ops->unsignedDivide", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        print ")";
    }
    else {
        my $signedness = $cond->{value};
        if ($signedness) {
            # Signed x Signed
            print_func("ops->signedDivide", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
        else {
            print_func("ops->unsignedDivide", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
    }
}

sub print_div_rem_op {
    my ($lhs, $rhs, $cond, $curr_set, $lookup, $indent_lvl) = @_;
    if (!$cond->is_num_node()) {
        print "(";
        print_ast($cond, $curr_set, $lookup, $indent_lvl + 1);
        print ") ? (";
        # Signed x Signed
        print_func("ops->signedModulo", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        print ") : (";
        # Unsigned x Unsigned
        print_func("ops->unsignedModulo", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        print ")";
    }
    else {
        my $signedness = $cond->{value};
        if ($signedness) {
            # Signed x Signed
            print_func("ops->signedModulo", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
        else {
            print_func("ops->unsignedModulo", [$lhs, $rhs], $curr_set, $lookup, $indent_lvl);
        }
    }
}

sub try_const_fold {
    my ($curr_node) = @_;
    if ($curr_node->is_num_node()) {
        return { ok => 1, value => $curr_node->{value} };
    }
    elsif ($curr_node->is_func_node()) {
        my $func_op = $curr_node->{value};
        my $func_args = $curr_node->{children};
        if ($func_op eq ASTType::OP_ADD) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => $lhs_result->{value} + $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_SUB) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => $lhs_result->{value} - $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_MUL) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => $lhs_result->{value} * $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_DIV_QUOT) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => $lhs_result->{value} / $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_DIV_REM) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => $lhs_result->{value} % $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_NEG) {
            my $operand_result = try_const_fold($func_args->[0]);
            if (!$operand_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => -$operand_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_SHIFT_LEFT) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => $lhs_result->{value} << $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_SHIFT_RIGHT) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => ($lhs_result->{value} & 0xffffffff) >> $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_SHIFT_RIGHT_ARITH) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => $lhs_result->{value} >> $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_ROTATE_LEFT) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            my $x = $lhs_result->{value};
            my $n = $rhs_result->{value};
            return { ok => 1, value => (($x << $n) | ($x >> (XLENBITS - $n))) & ((1 << XLENBITS) - 1)};
        }
        elsif ($func_op eq ASTType::OP_ROTATE_RIGHT) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            my $x = $lhs_result->{value};
            my $n = $rhs_result->{value};
            return { ok => 1, value => (($x >> $n) | ($x << (XLENBITS - $n))) & ((1 << XLENBITS) - 1)};
        }
        elsif ($func_op eq ASTType::OP_BITWISE_AND) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => $lhs_result->{value} & $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_BITWISE_OR) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => $lhs_result->{value} | $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_BITWISE_XOR) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => $lhs_result->{value} ^ $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_BITWISE_NOT) {
            my $operand_result = try_const_fold($func_args->[0]);
            if (!$operand_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => ~$operand_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_BOOL_AND) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => $lhs_result->{value} && $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_BOOL_OR) {
            my $lhs_result = try_const_fold($func_args->[0]);
            if (!$lhs_result->{ok}) {
                return { ok => 0 };
            }
            my $rhs_result = try_const_fold($func_args->[1]);
            if (!$rhs_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => $lhs_result->{value} || $rhs_result->{value}};
        }
        elsif ($func_op eq ASTType::OP_BOOL_NOT) {
            my $operand_result = try_const_fold($func_args->[0]);
            if (!$operand_result->{ok}) {
                return { ok => 0 };
            }
            return { ok => 1, value => !$operand_result->{value}};
        }
        else {
            return { ok => 0 };
        }
    }
    else {
        return { ok => 0 };
    }
}

sub print_rose_code {
    my ($self, $body, $args, $curr_set) = @_;
    print_indent("struct IP_$curr_set : P {\n", 0);
    print_indent("void p(D d, Ops ops, I insn, A args, B raw) {\n", 1);
    # Generate ROSE C++ definition code
    if ($curr_set =~ /^LOAD$/) {
        print_indent("SgAsmExpression *rd = args[0];\n", 2);
        print_load_rose_code();

        # For Read / Write instructions, instruction width and signness is not defined in SAIL
        # So we generate them statically
    }
    elsif ($curr_set =~ /^STORE$/) {
        print_indent("SgAsmExpression *rs2 = args[0];\n", 2);
        print_store_rose_code();
    }
    elsif ($curr_set =~ /^C_.*$/) {
        my $implicit_regs = Set::Scalar->new();
        foreach my $new_arg (@{$ArgXlat::c_insn_new_arg{$curr_set}}) {
            if (($new_arg->{kind} // "index") eq "fixed") {
                my $reg_idx = $new_arg->{reg} // -1;
                print_indent("SgAsmDirectRegisterExpression dre$reg_idx\{d->findRegister(\"x$reg_idx\", XLENBITS)\};\n", 2);
                $implicit_regs->insert($reg_idx);
            }
        }
        my $new_args = join(", ", map {
                if ($_->{type} // "index" eq "fixed") {
                    "dre" . $_->{reg} // 0;
                }
                else {
                    "args[" . ($_->{index} // 0) . "]";
                }
            } @{$ArgXlat::c_insn_new_arg{$curr_set}});
        print_indent("SgAsmExpressionPtrList new_args{$new_args};\n", 2);
    }
    else {
        foreach my $arg (@$args) {
            my $arg_id = $arg->{P_id}->[0]->{Id};
            my $arg_idx = $ArgXlat::sail_rose_args_map{$curr_set}->{$arg_id};
            if ($arg_id =~ /(imm|rs\d*|rd|shamt)/) {
                my $id = $arg_id eq "shamt" ? "imm" : $arg_id;
                print_indent("SgAsmExpression *$id = args[$arg_idx];\n" , 2);
            }
        }
        if ($curr_set =~ /^LOADRES|STORECON|AMO$/) {
            print_indent("size_t width_bytes = lrsc_width_str(insn);\n", 2);
        }
        if ($curr_set =~ /^AMO$/) {
            print_indent("bool is_unsigned = amo_signed_str(insn);\n", 2);
        }
    }

    # Parse function body
    # Generate ROSE C++ code

    my $body_node = ASTBuild->parse_ast($body, $curr_set);
    print_ast($body_node, $curr_set, {}, 2);
    print_indent("}\n", 1);
    print_indent("};\n\n", 0);
}

sub print_ast {
    my ($ast, $curr_set, $lookup, $indent_lvl) = @_;
    if ($ast->is_null_node()) {
        return;
    }
    elsif ($ast->is_num_node()) {
        print $ast->{value};
    }
    elsif ($ast->is_id_node() || $ast->is_var_node()) {
        my $value = $ast->{value};
        if (exists $lookup->{$value} && exists $lookup->{$value}->{is_cpp_var}) {
            print "ops->number_(@{[XLENBITS]}, $value)";
        }
        else {
            print $value;
        }
    }
    elsif ($ast->is_func_node()) {
        my $func_op = $ast->{value};
        my $func_args = $ast->{children};

        if ($func_op eq ASTType::OP_MEM_READ) {
            print_func("d->readMemory", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_MEM_WRITE) {
            print_indent("", $indent_lvl);
            print_func("d->writeMemory", $func_args, $curr_set, $lookup, $indent_lvl);
            print ";\n";
        }
        elsif ($func_op eq ASTType::OP_EFFECTIVE_ADDRESS) {
            print_func("d->effectiveAddress", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        # Handle generic ones
        # Print the function name, "(", arguments, and ")" respectively
        elsif ($func_op eq ASTType::OP_SIGN_EXTEND) {
            print_func("d->SignExtend", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_ZERO_EXTEND) {
            print_func("d->ZeroExtend", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_READ_REG) {
            print_func("d->read", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_READ_IMM) {
            print_func("d->read", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_WRITE_REG) {
            # Write register will be in its own line, so indent
            if ($func_args->[1]->is_match_node()) {
                # We need to use temporary variable for switch because in C++
                # switch statement cannot be assigned directly to a variable
                print_declare_if_undeclared(TEMP_VAR, $lookup, $indent_lvl);
                my $match_cases = $func_args->[1]->{children};
                my $key = $func_args->[1]->{value};
                print_switch($key, ASTNode->new_var_node(TEMP_VAR), $match_cases, $curr_set, $lookup, $indent_lvl);
                $func_args->[1] = ASTNode->new_var_node(TEMP_VAR);
                print_indent("", $indent_lvl);
                print_func("d->write", $func_args, $curr_set, $lookup, $indent_lvl);
            }
            else {
                # If assignment node exists, they need to be printed out first
                if ($func_args->[1]->is_assign_node()) {
                    my $curr_node = $func_args->[1];
                    while ($curr_node->is_assign_node()) {
                        my $var = $curr_node->{value};
                        my $expr = $curr_node->{children}->[0];
                        print_assign($var, $expr, $curr_set, $lookup, $indent_lvl);
                        $curr_node = $curr_node->{siblings}->[0];
                    }
                    print_indent("", $indent_lvl);
                    print_func("d->write", [$curr_node], $curr_set, $lookup, $indent_lvl);
                }
                else {
                    print_indent("", $indent_lvl);
                    print_func("d->write", $func_args, $curr_set, $lookup, $indent_lvl);
                }
            }
        }
        elsif ($func_op eq ASTType::OP_CONCAT) {
            print_func("ops->concat", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_NUMBER) {
            print_func("ops->number_", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_BOOL) {
            print_func("ops->boolean_", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_ADD) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print_func("ops->add", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_SUB) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print_func("ops->subtract", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_MUL) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                my $lhs_node = $func_args->[0];
                my $rhs_node = $func_args->[1];
                # In ROSE, multiplication is split into signedMultiply, unsignedMultiply, and signedUnsignedMultiply
                # Determining which version of multiplication to apply is painful
                # Here, we look for signedness attributes to determine which version of multiply to use
                # The default in SAIL is signed multiply
                my $lhs_signedness = 1;
                my $rhs_signedness = 1;

                # First case, signedness is determined through if and else
                # In this case, we write a C++ switch statement to determine which version of multiply to use
                my $lhs = $lhs_node->{value};
                my $rhs = $rhs_node->{value};
                my $lhs_lookup_ref_node = $lookup->{$lhs}->{ref};
                my $rhs_lookup_ref_node = $lookup->{$rhs}->{ref};
                my $lhs_lookup_var_node = $lookup->{$lhs}->{var};
                my $rhs_lookup_var_node = $lookup->{$rhs}->{var};
                if (exists $lhs_lookup_var_node->{attributes}->{signedness}) {
                    $lhs_signedness = $lhs_lookup_var_node->{attributes}->{signedness};
                }
                elsif (exists $lhs_lookup_var_node->{attributes}->{ite_signedness}) {
                    $lhs_signedness = ParserConst::ITE_SIGNEDNESS;
                }
                if (exists $rhs_lookup_var_node->{attributes}->{signedness}) {
                    $rhs_signedness = $rhs_lookup_var_node->{signedness};
                }
                elsif (exists $rhs_lookup_var_node->{attributes}->{ite_signedness}) {
                    $rhs_signedness = ParserConst::ITE_SIGNEDNESS;
                }

                my $lhs_cond;
                if ($lhs_signedness == ParserConst::ITE_SIGNEDNESS) {
                    if ($lhs_lookup_ref_node->is_func_node()) {
                        $lhs_cond = $lhs_lookup_ref_node->{children}->[0];
                    }
                    elsif ($lhs_lookup_ref_node->is_ternary_node()) {
                        $lhs_cond = $lhs_lookup_ref_node->{value};
                    }
                    else {
                        $lhs_cond = ASTNode->new_num_node($lhs_signedness);
                    }
                }
                else {
                    $lhs_cond = ASTNode->new_num_node($lhs_signedness);
                }
                my $rhs_cond;
                if ($rhs_signedness == ParserConst::ITE_SIGNEDNESS) {
                    if ($rhs_lookup_ref_node->is_func_node()) {
                        $rhs_cond = $rhs_lookup_ref_node->{children}->[0];
                    }
                    elsif ($rhs_lookup_ref_node->is_ternary_node()) {
                        $rhs_cond = $rhs_lookup_ref_node->{value};
                    }
                    else {
                        $rhs_cond = ASTNode->new_num_node($rhs_signedness);
                    }
                }
                else {
                    $rhs_cond = ASTNode->new_num_node($rhs_signedness);
                }

                print_mul_op($lhs_node, $rhs_node, $lhs_cond, $rhs_cond, $curr_set, $lookup, $indent_lvl);

            }
            # Not enough evidence to determine which version of multiplication to use
            # The default in SAIL is signed multiply
            #else {
            #print_func("ops->signedMultiply", $func_args, $curr_set, $lookup, $indent_lvl);
                #}
        }
        elsif ($func_op eq ASTType::OP_DIV_QUOT) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                my $lhs_node = $func_args->[0];
                my $rhs_node = $func_args->[1];

                # In ROSE, division is split into signedDivide and unsignedDivide

                # The default in SAIL is signed divide
                my $signedness = 1;

                # Determining which version of division to apply is painful
                # Here, we look for signedness attributes to determine which version of division to use
                my $lhs_value = $lhs_node->{value};
                my $lhs_lookup_ref_node = $lookup->{$lhs_value}->{ref};
                my $lhs_lookup_var_node = $lookup->{$lhs_value}->{var};
                if (exists $lhs_lookup_var_node->{attributes}->{signedness}) {
                    $signedness = $lhs_lookup_var_node->{attributes}->{signedness};
                }
                elsif (exists $lhs_lookup_var_node->{attributes}->{ite_signedness}) {
                    $signedness = ParserConst::ITE_SIGNEDNESS;
                }

                my $cond;
                if ($signedness == ParserConst::ITE_SIGNEDNESS) {
                    if ($lhs_lookup_ref_node->is_func_node()) {
                        $cond = $lhs_lookup_ref_node->{children}->[0];
                    }
                    elsif ($lhs_lookup_ref_node->is_ternary_node()) {
                        $cond = $lhs_lookup_ref_node->{value};
                    }
                    else {
                        $cond = ASTNode->new_num_node($signedness);
                    }
                }
                else {
                    $cond = ASTNode->new_num_node($signedness);
                }
                print_div_quot_op($lhs_node, $rhs_node, $cond, $curr_set, $lookup, $indent_lvl);

            }
            # Not enough evidence to determine which version of multiplication to use
            # The default in SAIL is signed multiply
            #else {
            #print_func("ops->signedMultiply", $func_args, $curr_set, $lookup, $indent_lvl);
                #}
        }
        elsif ($func_op eq ASTType::OP_DIV_REM) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                my $lhs_node = $func_args->[0];
                my $rhs_node = $func_args->[1];

                # In ROSE, division is split into signedDivide and unsignedDivide

                # The default in SAIL is signed divide
                my $signedness = 1;

                # Determining which version of division to apply is painful
                # Here, we look for signedness attributes to determine which version of division to use
                my $lhs_value = $lhs_node->{value};
                my $lhs_lookup_ref_node = $lookup->{$lhs_value}->{ref};
                my $lhs_lookup_var_node = $lookup->{$lhs_value}->{var};
                if (exists $lhs_lookup_var_node->{attributes}->{signedness}) {
                    $signedness = $lhs_lookup_var_node->{attributes}->{signedness};
                }
                elsif (exists $lhs_lookup_var_node->{attributes}->{ite_signedness}) {
                    $signedness = ParserConst::ITE_SIGNEDNESS;
                }

                my $cond;
                if ($signedness == ParserConst::ITE_SIGNEDNESS) {
                    if ($lhs_lookup_ref_node->is_func_node()) {
                        $cond = $lhs_lookup_ref_node->{children}->[0];
                    }
                    elsif ($lhs_lookup_ref_node->is_ternary_node()) {
                        $cond = $lhs_lookup_ref_node->{value};
                    }
                    else {
                        $cond = ASTNode->new_num_node($signedness);
                    }
                }
                else {
                    $cond = ASTNode->new_num_node($signedness);
                }
                print_div_rem_op($lhs_node, $rhs_node, $cond, $curr_set, $lookup, $indent_lvl);

            }
            # Not enough evidence to determine which version of multiplication to use
            # The default in SAIL is signed multiply
            #else {
            #print_func("ops->signedMultiply", $func_args, $curr_set, $lookup, $indent_lvl);
                #}
        }
        elsif ($func_op eq ASTType::OP_NEG) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print_func("ops->negate", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_IF_THEN_ELSE) {
            if ($func_args->[1]->is_block_node() || $func_args->[2]->is_block_node()) {
                my $if_ite_node = $func_args->[0];
                rec_add_ite($func_args->[1], $if_ite_node);
                my $then_ite_node = ASTNode->new_func_node(ASTType::OP_BOOL_NOT, [$func_args->[0]]);
                rec_add_ite($func_args->[2], $then_ite_node);
            }
            else {
                print_func("ops->ite", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_EXTRACT) {
            print "ops->extract(";
            print_ast($func_args->[0], $curr_set, $lookup, $indent_lvl);
            if ($func_args->[1]->is_number_node() && $func_args->[2]->is_number_node()) {
                my $lhs = $func_args->[1]->{children}->[0]->{value};
                my $rhs = $func_args->[2]->{children}->[0]->{value};
                print ", $lhs, $rhs";
            }
            else {
                print ", ";
                print_ast($func_args->[1], $curr_set, $lookup, $indent_lvl);
                print ", ";
                print_ast($func_args->[2], $curr_set, $lookup, $indent_lvl);

            }
            print ")";
        }
        elsif ($func_op eq ASTType::OP_SHIFT_LEFT) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print_func("ops->shiftLeft", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_SHIFT_RIGHT) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print_func("ops->shiftRight", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_SHIFT_RIGHT_ARITH) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print_func("ops->shiftRightArithmetic", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_ROTATE_LEFT) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print_func("ops->rotateLeft", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_ROTATE_RIGHT) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print_func("ops->rotateRight", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_BITWISE_AND) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print_func("ops->and_", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_BITWISE_OR) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print_func("ops->or_", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_BITWISE_XOR) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print_func("ops->xor_", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_BITWISE_NOT) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print_func("ops->invert", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op eq ASTType::OP_BOOL_AND) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print "ops->and_(ops->boolean_(";
                print_ast($func_args->[0], $curr_set, $lookup, $indent_lvl);
                print "), ops->boolean_(";
                print_ast($func_args->[1], $curr_set, $lookup, $indent_lvl);
                print "))";
            }
        }
        elsif ($func_op eq ASTType::OP_BOOL_OR) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print "ops->or_(ops->boolean_(";
                print_ast($func_args->[0], $curr_set, $lookup, $indent_lvl);
                print "), ops->boolean_(";
                print_ast($func_args->[1], $curr_set, $lookup, $indent_lvl);
                print "))";
            }
        }
        elsif ($func_op eq ASTType::OP_BOOL_NOT) {
            my $const_fold_result = try_const_fold($ast);
            if ($const_fold_result->{ok}) {
                print $const_fold_result->{value};
            }
            else {
                print "ops->invert(ops->boolean_(";
                print_ast($func_args->[0], $curr_set, $lookup, $indent_lvl);
                print "))";
            }
        }
        elsif ($func_op eq ASTType::OP_TO_BOOL) {
            print_func("ops->ite", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_IS_EQUAL) {
            print_func("ops->isEqual", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_IS_NOT_EQUAL) {
            print_func("ops->isNotEqual", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_IS_SIGNED_LESS_THAN) {
            print_func("ops->isSignedLessThan", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_IS_SIGNED_GREATER_THAN) {
            print_func("ops->isSignedGreaterThan", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_IS_SIGNED_LESS_THAN_EQUAL) {
            print_func("ops->isSignedLessThanOrEqual", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_IS_SIGNED_GREATER_THAN_EQUAL) {
            print_func("ops->isSignedGreaterThanOrEqual", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_IS_UNSIGNED_LESS_THAN) {
            print_func("ops->isUnsignedLessThan", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_IS_UNSIGNED_GREATER_THAN) {
            print_func("ops->isUnsignedGreaterThan", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_IS_UNSIGNED_LESS_THAN_EQUAL) {
            print_func("ops->isUnsignedLessThanOrEqual", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_IS_UNSIGNED_GREATER_THAN_EQUAL) {
            print_func("ops->isUnsignedGreaterThanOrEqual", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_IS_ZERO) {
            print_func("d->isZero", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        # Handle special functions
        # Print the function all at once
        elsif ($func_op eq ASTType::OP_GET_PC) {
            print "PC";
        }
        elsif ($func_op eq ASTType::OP_GET_NEXT_PC) {
            print "ops->add(PC, ops->number_(@{[XLENBITS]}, insn->get_size()))";
        }
        elsif ($func_op eq ASTType::OP_SET_NEXT_PC) {
            print_indent("", $indent_lvl);
            print_func("d->BranchTo", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op eq ASTType::OP_EXTEND_VALUE) {
            my $target = $func_args->[0]->{value};
            print "(@{[IS_UNSIGNED_VAR]} ? d->SignExtend($target, @{[XLENBITS]}) : d->ZeroExtend($target, @{[XLENBITS]}))";
        }
    }
    elsif ($ast->is_block_node()) {
        my $children_node = $ast->{children};
        for my $i (0 .. $#$children_node) {
            my $child_node = $children_node->[$i];
            print_ast($child_node, $curr_set, $lookup, $indent_lvl);
            print ";\n" if $i != $#$children_node;
        }
    }
    elsif ($ast->is_match_node()) {
        my $key = $ast->{value};
        my $match_cases = $ast->{children};
        print_switch($key, ASTNode->new_var_node(TEMP_VAR), $match_cases, $curr_set, $lookup, $indent_lvl);
    }
    elsif ($ast->is_assign_node()) {
        my $id_node = $ast->{value};
        my $children_node = $ast->{children};
        # Signedness determination
        # Signedness can be determined if SAIL calls signed() or unsigned()
        # In the AST, if a function calls signed() or unsigned(),
        # The result AST will have a "signedness" attribute with value set to 0 or 1
        if ($children_node->[0]->is_var_node()) {
            my $signedness = $children_node->[0]->{attributes}->{signedness};
            $ast->{value}->append_attribute("signedness", $signedness);
        }
        elsif ($children_node->[0]->is_ternary_node()) {
            my $cond_node = $children_node->[0]->{value};
            if ($cond_node->is_id_node()) {
                my $cond_value = $cond_node->{value};
                if ($cond_value eq ParserConst::IS_UNSIGNED_VAR) {
                    $ast->{value}->append_attribute("ite_signedness", 1);
                }
            }
        }
        elsif ($children_node->[0]->is_func_node() && $children_node->[0]->{value} eq ASTType::OP_IF_THEN_ELSE) {
            $ast->{value}->append_attribute("ite_signedness", 1);
        }

        # The expression is foo = match(...) { ... }
        # C++ does not accept auto foo = switch(...) { ... }
        # We need to declare foo first, then have a switch statement that assigns foo to its corresponding value
        if ($id_node->is_vec_index_node()) {
            my $val = $id_node->{value}->{value};
            my $index_node = $id_node->{children}->[0];

            my $start_node_minus_1 = ASTNode->new_func_node(ASTType::OP_SUB, [$index_node, ASTNode->new_number_node(1)]);
            my $end_node_plus_1 = ASTNode->new_func_node(ASTType::OP_ADD, [$index_node, ASTNode->new_number_node(1)]);

            print_assign(ASTNode->new_var_node(TEMP_VAR), $children_node->[0], $curr_set, $lookup, $indent_lvl);
            print_indent("", $indent_lvl);
            print "$val = ";
            print "ops->concat(ops->extract($val, ops->number_(@{[XLENBITS]}, 0), ";
            print_ast($start_node_minus_1, $curr_set, $lookup, $indent_lvl);
            print "), ";
            print "ops->concat(@{[TEMP_VAR]}, ";
            print "ops->extract($val, ";
            print_ast($end_node_plus_1, $curr_set, $lookup, $indent_lvl);
            print ", ops->number_(@{[XLENBITS]}, @{[XLENBITS-1]}))));\n";
        }
        if ($id_node->is_vec_range_node()) {
            my $val = $id_node->{value}->{value};
            my ($start_node, $end_node) = @{$id_node->{children}};

            my $start_node_minus_1 = ASTNode->new_func_node(ASTType::OP_SUB, [$start_node, ASTNode->new_number_node(1)]);
            my $end_node_plus_1 = ASTNode->new_func_node(ASTType::OP_ADD, [$end_node, ASTNode->new_number_node(1)]);

            print_assign(ASTNode->new_var_node(TEMP_VAR), $children_node->[0], $curr_set, $lookup, $indent_lvl);
            print_indent("", $indent_lvl);
            print "$val = ";
            print "ops->concat(ops->extract($val, ops->number_(@{[XLENBITS]}, 0), ";
            print_ast($start_node_minus_1, $curr_set, $lookup, $indent_lvl);
            print "), ";
            print "ops->concat(@{[TEMP_VAR]}, ";
            print "ops->extract($val, ";
            print_ast($end_node_plus_1, $curr_set, $lookup, $indent_lvl);
            print ", ops->number_(@{[XLENBITS]}, @{[XLENBITS-1]}))));\n";
        }
        elsif ($children_node->[0]->is_match_node()) {
            print_declare($id_node->{value}, $indent_lvl);
            my $key = $children_node->[0]->{value};
            my $match_cases = $children_node->[0]->{children};
            print_switch($key, $id_node, $match_cases, $curr_set, $lookup, $indent_lvl);
        }
        else {
            print_assign($id_node, $children_node->[0], $curr_set, $lookup, $indent_lvl);
        }
    }
    elsif ($ast->is_hex_node()) {
        my $hex_str = $ast->{value};
        my $hex_value = "0x$hex_str";
        my $len = length($hex_str) * 4;
        print "ops->number_($len, $hex_value)";
    }
    elsif ($ast->is_bin_node()) {
        my $bin_str = $ast->{value};
        my $hex_value = sprintf("%x", oct("0b$bin_str"));
        my $len = length($bin_str);
        print "ops->number_($len, $hex_value)";
    }
    elsif ($ast->is_return_node()) {
        print_indent("return;\n", $indent_lvl);
    }
    elsif ($ast->is_convert_node()) {
        my $conv_insn = $ast->{value}->{insn};
        my $conv_type = $ast->{value}->{type};
        if ($conv_insn =~ /^LOAD$/) {
            my $is_unsigned = ($ArgsXlat::conv_args_tuple->[0]->[3]->{E_lit}->[0]) eq "L_true";
            my $width_bytes = $ArgsXlat::conv_args_tuple->[0]->[4]->{E_lit}->[0]->{L_num};
            if (!$is_unsigned) {
                if ($width_bytes eq "1") {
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
            my $width_bytes = $ArgXlat::conv_args_tuple->[0]->[3]->{E_lit}->[0]->{L_num};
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
        my $orig_insn_mnemonic = "\"$conv_insn\"";
        my $orig_rose_insn = "rose_riscv64_op_$conv_insn";

        print_indent("SgAsmRiscv64Instruction new_insn{0, $orig_insn_mnemonic, $orig_rose_insn};\n", 2);
        print_indent("auto conv = Riscv64::IP_$conv_type\{\};\n", 2);
        print_indent("conv.p(d, ops, &new_insn, new_args, raw);\n", 2);
    }
    elsif ($ast->is_ternary_node()) {
        print "((";
        print_ast($ast->{value}, $curr_set, $lookup, $indent_lvl);
        print ") ? (";
        print_ast($ast->{children}->[0], $curr_set, $lookup, $indent_lvl);
        print ") : (";
        print_ast($ast->{children}->[1], $curr_set, $lookup, $indent_lvl);
        print "))";
    }
    elsif ($ast->is_for_node()) {
        my $i = $ast->{value}->{value};
        $lookup->{$i} = { is_cpp_var => 1 };
        my $ord = $ast->{attributes}->{ord};
        my ($init_node, $fini_node, $step_node, $block_node) = @{$ast->{children}};
        if ($ord eq "Ord_inc") {
            print_indent("", $indent_lvl);
            print "for ($i = ";
            print_ast($init_node, $curr_set, $lookup, $indent_lvl);
            print "; $i <= ";
            print_ast($fini_node, $curr_set, $lookup, $indent_lvl);
            print "; i += ";
            print_ast($step_node, $curr_set, $lookup, $indent_lvl);
            print ") {\n";
            print_ast($block_node, $curr_set, $lookup, $indent_lvl + 1);
            print_indent("}\n", $indent_lvl);
        }
        elsif ($ord eq "Ord_dec") {

        }
    }
    elsif ($ast->is_field_node()) {
        print $ast->{value}->{var};
        print "_";
        print $ast->{value}->{field};
    }

    # Finally, handle all sibling nodes
    my $siblings_node = $ast->{siblings};
    for my $i (0 .. $#$siblings_node) {
        my $sibling_node = $siblings_node->[$i];
        print_ast($sibling_node, $curr_set, $lookup, $indent_lvl);
    }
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

#sub rec_add_ite {
#my ($curr_node, $append_cond_node, $append_if) = @_;
#my $children_node = $curr_node->{children};
#my $siblings_node = $curr_node->{siblings};
#foreach my $child_node (@$children_node) {
#if ($child_node->is_assign_node()) {
#my $grandchild_node = $child_node->{children}->[0];
#if ($grandchild_node->is_func_node()) {
#my $orig_cond_node = $grandchild_node->{children}->[0];
#my $nullptr_node = ASTNode->new_id_node(CPP_NULLPTR);
#my $new_ite_node = ($append_if) ? ASTNode->new_func_node(ASTType::OP_IF_THEN_ELSE, [$append_cond_node, $orig_cond_node, $nullptr_node]) : ASTNode->new_func_node(ASTType::OP_IF_THEN_ELSE, [$append_cond_node, $nullptr_node, $orig_cond_node]);
#$grandchild_node->{children}->[0] = $new_ite_node;
#}
#elsif ($grandchild_node->is_match_node()) {
#my $match_cases_node = $grandchild_node->{children};
#foreach my $match_node (@$match_cases_node) {
#my $match_value_node = $match_node->{value}->{value};
#my $new_match_value_node = ($append_if) ? ASTNode->new_func_node(ASTType::OP_IF_THEN_ELSE, [$append_cond_node, $match_value_node, $nullptr_node]) : ASTNode->new_func_node(ASTType::OP_IF_THEN_ELSE, [$append_cond_node, $nullptr_node, $match_value_node]);
#}
#}
#}
#elsif ($child_node->is_block_node()) {
#rec_add_ite($child_node, $new_cond_node);
#}
#}
#foreach my $sibling_node (@$siblings_node) {
#rec_add_ite($sibling_node, $new_cond_node);
#}
#}

1;
