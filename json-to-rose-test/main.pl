#!/usr/bin/env perl

use strict;
use warnings;

use JSON;
use File::Slurp;
use Data::Dumper;
use Carp::Assert;
use FindBin;

use lib "$FindBin::Bin";
use ArgXlat;
use ASTNode;
use ASTType;
use ASTBuild;
use PrintROSE;
use ParserConst;

my $riscv_ast_json_file = "sail_semantics.json";
my $riscv_ast_json_str = read_file($riscv_ast_json_file);
my $riscv_ast_json = decode_json($riscv_ast_json_str);
my $riscv_ast = $riscv_ast_json->{"ast"};
my $curr_set;

sub json_to_rose() {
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

                next unless $ParserConst::riscv_subsets->has($function_id_name);

                $curr_set = $function_id_name;

                my $function_args = $function_head->{"P_app"}[1]->[0]->{"P_tuple"}->[0];
                PrintROSE->print_rose_code($function_body, $function_args, $curr_set);
            }
        }
    }
}
#
# instruction "execute" functions
#

# Translate immediate and registers to d->read(...)

json_to_rose();
