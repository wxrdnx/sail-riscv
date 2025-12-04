package ASTNode;

use strict;
use warnings;
use Exporter 'import';
use FindBin;

use lib "$FindBin::Bin";
use ASTType;
use ParserConst;
use Data::Dumper;

our @EXPORT_OK = qw(new);

sub new {
    my ($class, %args) = @_;
    my $self = {
        type       => $args{type} // ASTType::LIT_NULL,
        value      => $args{value} // undef,
        attributes => $args{attributes} // {},
        children   => $args{children} // [],
        siblings   => $args{siblings} // [],
    };
    return bless $self, $class;
}

sub new_null_node {
    my ($class) = @_;
    return $class->new(type => ASTType::LIT_NULL);
}

sub new_num_node {
    my ($class, $value) = @_;
    return $class->new(type => ASTType::LIT_NUM, value => $value);
}

sub new_id_node {
    my ($class, $id) = @_;
    return $class->new(type => ASTType::LIT_ID, value => $id);
}

sub new_hex_node {
    my ($class, $hex, $args) = @_;
    return $class->new(type => ASTType::LIT_HEX, value => $hex, children => $args);
}

sub new_bin_node {
    my ($class, $bin, $args) = @_;
    return $class->new(type => ASTType::LIT_BIN, value => $bin, children => $args);
}

sub new_var_node {
    my ($class, $id) = @_;
    return ASTNode->new(type => ASTType::EXP_VAR, value => $id);
}

sub new_lit_node {
    my ($class, $value) = @_;
    return $class->new(type => ASTType::EXP_LIT, value => $value);
}

sub new_func_node {
    my ($class, $id, $args) = @_;
    return $class->new(type => ASTType::EXP_FUNC, value => $id, children => $args);
}

sub new_tuple_node {
    my ($class, $tuple_elem) = @_;
    return ASTNode->new(type => ASTType::EXP_TUPLE, children => $tuple_elem);
}

sub new_wild_node {
    return ASTNode->new(type => ASTType::EXP_WILD);
}

sub new_block_node {
    my ($class, $asts) = @_;
    return $class->new(type => ASTType::EXP_BLOCK, children => $asts);
}

sub new_for_node {
    my ($class, $i, $init, $fini, $step, $ord, $block) = @_;
    return $class->new(type => ASTType::EXP_FOR, value => $i, children => [$init, $fini, $step, $block], attributes => { ord => $ord });
}

sub new_assign_node {
    my ($class, $id, $exp) = @_;
    return $class->new(type => ASTType::EXP_ASSIGN, value => $id, children => [$exp]);
}

sub new_match_node {
    my ($class, $id, $match_list_node) = @_;
    return ASTNode->new(type => ASTType::EXP_MATCH, value => $id, children => $match_list_node);
}

sub new_match_op_node {
    my ($class, $key, $value) = @_;
    return ASTNode->new(type => ASTType::EXP_MATCH_OP, value => { key => $key, value => $value });
}

sub new_app_node {
    my ($class, $id, $args) = @_;
    return ASTNode->new(type => ASTType::EXP_APP, value => $id, children => $args);
}

sub new_ternary_node {
    my ($class, $id, $if_node, $else_node) = @_;
    return $class->new(type => ASTType::EXP_TERNARY, value => $id, children => [$if_node, $else_node]);
}

sub new_return_node {
    my ($class) = @_;
    return $class->new(type => ASTType::EXP_RETURN);
}

sub new_field_node {
    my ($class, $var, $field) = @_;
    return $class->new(type => ASTType::EXP_FIELD, value => { var => $var, field => $field });
}

sub new_convert_node {
    my ($class, $conv_insn, $conv_type) = @_;
    return $class->new(type => ASTType::EXP_CONVERT, value => { insn => $conv_insn, type => $conv_type});
}

sub new_exception_node {
    my ($class) = @_;
    return $class->new(type => ASTType::EXP_EXCEPTION);
}

sub new_number_node {
    my ($class, $value) = @_;
    return $class->new(type => ASTType::EXP_FUNC, value => ASTType::OP_NUMBER, children => [ASTNode->new_num_node(ParserConst::XLENBITS), ASTNode->new_num_node($value)]);
}

sub new_bool_node {
    my ($class, $value) = @_;
    return $class->new(type => ASTType::EXP_FUNC, value => ASTType::OP_BOOL, children => [ASTNode->new_num_node($value)]);
}

sub new_ite_node {
    my ($class, $cond, $if, $else) = @_;
    return $class->new(type => ASTType::EXP_FUNC, value => ASTType::OP_IF_THEN_ELSE, children => [$cond, $if, $else]);
}

sub new_vec_index_node {
    my ($class, $vector, $index) = @_;
    return $class->new(type => ASTType::EXP_VEC_INDEX, value => $vector, children => [$index]);
}

sub new_vec_range_node {
    my ($class, $vector, $start, $end) = @_;
    return $class->new(type => ASTType::EXP_VEC_RANGE, value => $vector, children => [$start, $end]);
}

sub is_null_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::LIT_NULL;
}

sub is_id_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::LIT_ID;
}

sub is_num_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::LIT_NUM;
}

sub is_bin_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::LIT_BIN;
}

sub is_hex_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::LIT_HEX;
}

sub is_func_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_FUNC;
}

sub is_tuple_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_TUPLE;
}

sub is_wild_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_WILD;
}

sub is_block_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_BLOCK;
}

sub is_for_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_FOR;
}

sub is_assign_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_ASSIGN;
}

sub is_match_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_MATCH;
}

sub is_match_op_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_MATCH_OP;
}

sub is_app_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_APP;
}

sub is_ternary_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_TERNARY;
}

sub is_return_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_RETURN;
}

sub is_field_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_FIELD;
}

sub is_convert_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_CONVERT;
}

sub is_exception_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_EXCEPTION;
}

sub is_number_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_FUNC && $self->{value} eq ASTType::OP_NUMBER;
}

sub is_bool_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_FUNC && $self->{value} eq ASTType::OP_BOOL;
}

sub is_ite_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_FUNC && $self->{value} eq ASTType::OP_IF_THEN_ELSE;
}

sub is_lit_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_LIT;
}

sub is_var_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_VAR;
}

sub is_vec_index_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_VEC_INDEX;
}

sub is_vec_range_node {
    my ($self) = @_;
    return $self->{type} eq ASTType::EXP_VEC_RANGE;
}

sub attribute_exists {
    my ($self, $attr_key) = @_;
    return exists $self->{attribute}->{$attr_key};
}

sub append_child {
    my ($self, $child) = @_;
    push @{$self->{children}}, $child;
}

sub append_sibling {
    my ($self, $sibling) = @_;
    push @{$self->{siblings}}, $sibling;
}

sub append_attribute {
    my ($self, $attr_key, $attr_value) = @_;
    $self->{attributes}->{$attr_key} = $attr_value;
}

1;
