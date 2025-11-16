package PrintROSE;

use strict;
use warnings;
use Exporter 'import';

use lib "$FindBin::Bin";
use ArgXlat;
use ASTBuild;
use ASTNode;
use ParserConst qw(INDENT XLENBITS TEMP_VAR IS_UNSIGNED_VAR WIDTH_BYTES_VAR);

use Data::Dumper;

sub print_func {
    my ($func_name, $func_args, $curr_set, $lookup, $indent_lvl) = @_;
    my @args = @{$func_args};
    print $func_name;
    print "(";
    for my $i (0 .. $#args) {
        print_ast($args[$i], $curr_set, $lookup, $indent_lvl);
        print ", " if $i != $#args;
    }
    print ")";
}

sub print_indent {
    my ($code, $indent_lvl) = @_;
    print " " x (INDENT * $indent_lvl) . $code;
}

sub print_declare {

}

sub print_switch {
    my ($match_var, $match_exprs, $curr_set, $lookup, $indent_lvl) = @_;
    my @children_ast = @$match_exprs;
    print_indent("switch ($match_var) {\n", $indent_lvl);
    for my $i (0 .. $#children_ast) {
        my $child_ast = $children_ast[$i];
        if ($child_ast->{type} == ASTType::EXP_MATCH_OP) {
            my $key = $child_ast->{value}->[0]->{key}->{value};
            my $value = $child_ast->{value}->[0]->{value};
            # change op to riscv64_rose_..._op
            $key = "rose_riscv64_op_\L$key";
            $key =~ tr/./_/;                
            if ($curr_set eq "AMO") {                                        
                # In Capstone, AQ and RL are treated as separate instructions
                # Thus, we need to add all these cases back                  
                print_indent("case ${key}_w:\n", $indent_lvl);
                print_indent("case ${key}_w_aq:\n", $indent_lvl);
                print_indent("case ${key}_w_aq_rl:\n", $indent_lvl);
                print_indent("case ${key}_w_rl:\n", $indent_lvl);
                print_indent("case ${key}_d:\n", $indent_lvl);
                print_indent("case ${key}_d_aq:\n", $indent_lvl);
                print_indent("case ${key}_d_aq_rl:\n", $indent_lvl);
                print_indent("case ${key}_d_rl:\n", $indent_lvl);
            }
            else {
                print_indent("case $key:\n", $indent_lvl + 1);
            }
            print_indent(TEMP_VAR, $indent_lvl + 2);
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

}

sub print_rose_code {
    my ($self, $body, $args, $curr_set) = @_;
    print_indent("struct IP_$curr_set : P {\n", 0);
    print_indent("void p(D d, Ops ops, I insn, A args, B raw) {\n", 1);
    # Generate ROSE C++ definition code
    if ($curr_set =~ /^LOAD$/) {
        print_indent("SgAsmExpression *rd = args[0];\n", 2);
        print_indent("enum Riscv64InstructionKind op = insn->get_kind();\n", 2);
        print_load_rose_code();

        # For Read / Write instructions, instruction width and signness is not defined in SAIL
        # So we generate them statically
    }
    elsif ($curr_set =~ /^STORE$/) {
        print_indent("SgAsmExpression *rs2 = args[0];\n", 2);
        print_indent("enum Riscv64InstructionKind op = insn->get_kind();\n", 2);
        print_indent("BaseSemantics::SValuePtr write_addr = d->effectiveAddress(args[1]);\n", 2);
        print_store_rose_code();
    }
    elsif ($curr_set =~ /^C_.*$/) {
        my $implicit_regs = Set::Scalar->new();
        foreach my $new_arg (@{$ArgXlat::c_insn_new_arg{$curr_set}}) {
            if (($new_arg->{"kind"} // "index") eq "fixed") {
                my $reg_idx = $new_arg->{"reg"} // -1;
                print_indent("SgAsmDirectRegisterExpression dre$reg_idx\{d->findRegister(\"x$reg_idx\", XLENBITS)\};\n", 2);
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
        print_indent("SgAsmExpressionPtrList new_args{$new_args};\n", 2);
    }
    else {
        foreach my $arg (@$args) {
            my $arg_id = $arg->{"P_id"}->[0]->{"Id"};
            my $arg_idx = $ArgXlat::sail_rose_args_map{$curr_set}->{$arg_id};
            if ($arg_id =~ /(imm|rs\d*|rd|shamt)/) {
                print_indent("SgAsmExpression *$arg_id = args[$arg_idx];\n" , 2);
            }
        }
        if ($curr_set =~ /^LOADRES|STORECON|AMO$/) {
            print_indent("size_t width_bytes = lrsc_width_str(insn);\n", 2);
        }
        if ($curr_set =~ /^LOADRES$/) {
            print_indent("BaseSemantics::SValuePtr read_addr = d->effectiveAddress(rs1);\n", 2);
        }
        if ($curr_set =~ /^STORECON$/) {
            print_indent("BaseSemantics::SValuePtr write_addr = d->effectiveAddress(rs1);\n", 2);
        }
        if ($curr_set =~ /^AMO$/) {
            print_indent("bool is_unsigned = amo_signed_str(insn);\n", 2);
            print_indent("BaseSemantics::SValuePtr addr = d->effectiveAddress(rs1);\n", 2);
            print_indent("BaseSemantics::SValuePtr read_addr = addr;\n", 2);
            print_indent("BaseSemantics::SValuePtr write_addr = addr;\n", 2);
        }
        print_indent("enum Riscv64InstructionKind op = insn->get_kind();\n", 2);
    }

    # Parse function body
    # Generate ROSE C++ code

    # Ignore NOP instructions
    if ($curr_set !~ /^C_NOP$/) {
        my $body_ast = ASTBuild->parse_ast($body, $curr_set);
        print_ast($body_ast, $curr_set, {}, 2);
    }
    print_indent("}\n", 1);
    print_indent("};\n\n", 0);
}

sub print_ast {
    my ($ast, $curr_set, $lookup, $indent_lvl) = @_;
    my $ast_type = $ast->{type};
    if ($ast_type == ASTType::NULL) {
        return;
    }
    elsif ($ast_type == ASTType::LIT_NUM || $ast_type == ASTType::LIT_ID
        || $ast_type == ASTType::EXP_VAR) {
        print $ast->{value};
    }
    elsif ($ast_type == ASTType::EXP_FUNC) {
        my $func_op = $ast->{value};
        my $func_args = $ast->{children};

        if ($func_op == ASTType::OP_VMEM_READ) {
        }
        elsif ($func_op == ASTType::OP_VMEM_WRITE) {

        }
        elsif ($func_op == ASTType::OP_MEM_WRITE_VALUE) {

        }
        elsif ($func_op == ASTType::OP_MEM_WRITE_EA) {

        }
        elsif ($func_op == ASTType::OP_ERROR_HANDLE) {

        }

        # Handle generic ones
        # Print the function name, "(", arguments, and ")" respectively
        elsif ($func_op == ASTType::OP_SIGN_EXTEND) {
            print_func("d->SignExtend(", $func_args, $curr_set, $lookup, $indent_lvl);
            return;
        }
        elsif ($func_op == ASTType::OP_ZERO_EXTEND) {
            print "d->ZeroExtend";
        }
        elsif ($func_op == ASTType::OP_READ) {

        }
        elsif ($func_op == ASTType::OP_READ_REG) {
            $func_args->[1] = ASTNode->new_value_node(XLENBITS);
            $func_args->[2] = ASTNode->new_value_node(0);
            print_func("d->read", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_READ_IMM) {
            $func_args->[1] = ASTNode->new_value_node(XLENBITS);
            $func_args->[2] = ASTNode->new_value_node(0);
            print_func("d->read", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_WRITE_REG) {
            print_indent("", $indent_lvl);
            if ($func_args->[1]->{type} == ASTType::EXP_MATCH) {
                # We need to use temporary variable for switch because in C++
                # switch statement cannot be assigned directly to a variable
                if (!exists $lookup->{TEMP_VAR}) {
                    # !lready indent, no need to indent
                    print "BaseSemantics::SValuePtr @{[TEMP_VAR]};\n";
                }
                my $match_cases = $func_args->[1]->{children};
                my $key = $func_args->[1]->{value}->{value};
                print_switch($key, $match_cases, $curr_set, $lookup, $indent_lvl);
                $func_args->[1] = ASTNode->new_id_node(TEMP_VAR);
                print_indent("", $indent_lvl);
                print_func("d->write", $func_args, $curr_set, $lookup, $indent_lvl);
            }
            else {
                print_func("d->write", $func_args, $curr_set, $lookup, $indent_lvl);
            }
        }
        elsif ($func_op == ASTType::OP_NUMBER) {
            $func_args->[1] = $func_args->[0];
            $func_args->[0] = ASTNode->new_value_node(XLENBITS);
            print_func("ops->number_", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_ADD) {
            print_func("ops->add", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_SUB) {
            print_func("ops->subtract", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_IF_THEN_ELSE) {
            print_func("ops->ite", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_EXTRACT) {
            print_func("ops->extract", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_SHIFT_LEFT) {
            print_func("ops->shiftLeft", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_SHIFT_RIGHT) {
            print_func("ops->shiftRight", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_SHIFT_RIGHT_ARITH) {
            print_func("ops->shiftRightArithmetic", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_BITWISE_AND) {
            print_func("ops->and_", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_BITWISE_OR) {
            print_func("ops->or_", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_BITWISE_XOR) {
            print_func("ops->xor_", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_IS_EQUAL) {
            print_func("ops->isEqual", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_IS_NOT_EQUAL) {
            print_func("ops->isNotEqual", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_IS_SIGNED_LESS_THAN) {
            print_func("ops->isSignedLessThan", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_IS_SIGNED_GREATER_THAN) {
            print_func("ops->isSignedGreaterThan", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_IS_SIGNED_LESS_THAN_EQUAL) {
            print_func("ops->isSignedLessThanOrEqual", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_IS_SIGNED_GREATER_THAN_EQUAL) {
            print_func("ops->isSignedGreaterThanOrEqual", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_IS_UNSIGNED_LESS_THAN) {
            print_func("ops->isUnsignedLessThan", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_IS_UNSIGNED_GREATER_THAN) {
            print_func("ops->isUnsignedGreaterThan", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_IS_UNSIGNED_LESS_THAN_EQUAL) {
            print_func("ops->isUnsignedLessThanOrEqual", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_IS_UNSIGNED_GREATER_THAN_EQUAL) {
            print_func("ops->isUnsignedGreaterThanOrEqual", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        # Handle special functions
        # Print the function all at once
        elsif ($func_op == ASTType::OP_GET_PC) {
            print "PC";
        }
        elsif ($func_op == ASTType::OP_GET_NEXT_PC) {
            print "ops->add(PC, ops->number_(@{[XLENBITS]}, insn->get_size()))";
        }
        elsif ($func_op == ASTType::OP_SET_NEXT_PC) {
            print_indent("", $indent_lvl);
            print_func("d->BranchTo", $func_args, $curr_set, $lookup, $indent_lvl);
        }
        elsif ($func_op == ASTType::OP_EXTEND_VALUE) {
            my $target = $func_args->[0]->{value};
            print "(@{[IS_UNSIGNED_VAR]} ? d->SignExtend($target, @{[XLENBITS]}) : d->ZeroExtend($target, @{[XLENBITS]}))";
        }
    }
    elsif ($ast_type == ASTType::EXP_BLOCK) {
        my @children_ast = @{$ast->{children}};
        for my $i (0 .. $#children_ast) {
            my $child_ast = $children_ast[$i];
            print_ast($child_ast, $curr_set, $lookup, $indent_lvl);
            print ";\n" if $i != $#children_ast;
        }
    }
    elsif ($ast_type == ASTType::EXP_MATCH) {
        my $key = $ast->{value}->{value};
        my $match_cases = $ast->{children};
        print_switch($key, $match_cases, $curr_set, $lookup, $indent_lvl);
    }
    elsif ($ast_type == ASTType::EXP_ASSIGN) {
        my $id = $ast->{value}->{value};
        my @child_ast = @{$ast->{children}};
        my @siblings_ast = @{$ast->{siblings}};
        if ($child_ast[0]->{type} == ASTType::EXP_MATCH) {
            print_indent("BaseSemantics::SValuePtr $id;\n", $indent_lvl);
            print_ast($child_ast[0], $curr_set, $lookup, $indent_lvl);
        }
        else {
            if (exists $lookup->{$id}) {
                print_indent("$id = ", $indent_lvl);
            }
            else {
                print_indent("BaseSemantics::SValuePtr $id = ", $indent_lvl);
            }
            print_ast($child_ast[0], $curr_set, $lookup, $indent_lvl);
            print ";\n";
            $lookup->{$id} = $child_ast[0];
        }
        for my $i (0 .. $#siblings_ast) {
            my $sibling_ast = $siblings_ast[$i];
            print_ast($sibling_ast, $curr_set, $lookup, $indent_lvl);
        }
    }
    elsif ($ast_type == ASTType::EXP_MEM_READ) {
        my $id = $ast->{value}->[0];
        my $target = $ast->{value}->[1];
        # Dyninst combines read register and offset into the effective address
        # This is different from how SAIL handles memory read:
        # SAIL use the function vmem_read(rs1, offset, width, Read(Data), al, rl, res)
        # Here, let's just read the effective address directly from the argument
        # So that we don't need to deconstruct the argument and rebuild it
        my $arg_idx = $ArgXlat::sail_rose_args_map{$curr_set}->{$id};
        print "d->effectiveAddress(args[$arg_idx])";
    }
    elsif ($ast_type == ASTType::EXP_MEM_WRITE) {
        my $id = $ast->{value}->[0];
        my $target = $ast->{value}->[1];
        my $write_data = $ast->{value}->[2];
        # Dyninst combines write register and offset into the effective address
        # This is different from how SAIL handles memory write
        # SAIL use the function vmem_write(rs1, offset, width, write_data, Write(Data), al, rl, res)
        # Here, let's just read the effective address directly from the argument
        # So that we don't need to deconstruct the argument and rebuild it
        my $arg_idx = $ArgXlat::sail_rose_args_map{$curr_set}->{$id};
        print "d->effectiveAddress(args[$arg_idx]);\n";
        print_indent("", $indent_lvl);
        print "d->writeMemory($target, @{[WIDTH_BYTES_VAR]}, $write_data)";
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

1;
