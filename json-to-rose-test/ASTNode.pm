package ASTNode;

use strict;
use warnings;
use Exporter 'import';
use FindBin;

use lib "$FindBin::Bin";
use ASTType;
use Data::Dumper;

our @EXPORT_OK = qw(new);

sub new {
    my ($class, %args) = @_;
    my $self = {
        type       => $args{type} // ASTType::NULL,
        value      => $args{value} // undef,
        attributes => $args{attributes} // {},
        children   => $args{children} // [],
        siblings   => $args{siblings} // [],
    };
    return bless $self, $class;
}

sub new_null_node {
    my ($class) = @_;
    return $class->new(type => ASTType::NULL);
}

sub new_value_node {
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

sub new_func_node {
    my ($class, $id, $args) = @_;
    return $class->new(type => ASTType::EXP_FUNC, value => $id, children => $args);
}

sub new_var_node {
    my ($class, $id) = @_;
    return ASTNode->new(type => ASTType::EXP_VAR, value => $id);
}

sub new_app_node {
    my ($class, $id, $args) = @_;
    return ASTNode->new(type => ASTType::EXP_APP, value => $id, children => $args);
}

sub new_ternary_node {
    my ($class, $id, $args) = @_;
    return $class->new(type => ASTType::EXP_TERNARY, value => $id, children => $args);
}

sub new_mem_read_node {
    my ($class, $id, $target) = @_;
    return $class->new(type => ASTType::EXP_MEM_READ, value => [$id, $target]);
}

sub new_mem_write_node {
    my ($class, $id, $target, $write_data) = @_;
    return $class->new(type => ASTType::EXP_MEM_WRITE, value => [$id, $target, $write_data]);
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
    return ASTNode->new(type => ASTType::EXP_MATCH_OP, value => [{ key => $key, value => $value }]);
}

sub new_block_node {
    my ($class, $asts) = @_;
    return $class->new(type => ASTType::EXP_BLOCK, children => $asts);
}

sub is_null_node {
    my ($self) = @_;
    return $self->{type} == ASTType::NULL;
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
