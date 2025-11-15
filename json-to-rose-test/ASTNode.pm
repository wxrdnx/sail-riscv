package ASTNode;

use strict;
use warnings;
use Exporter 'import';
use FindBin;

use lib "$FindBin::Bin";
use ASTType;

our @EXPORT_OK = qw(new);

sub new {
    my ($class, %args) = @_;
    my $self = {
        type       => $args{type}       || ASTType::NULL,
        value      => $args{value}      || undef,
        attributes => $args{attributes} || {},
        children   => $args{children}   || [],
        siblings   => $args{siblings}    || [],
    };
    return bless $self, $class;
}

sub new_null_node {
    my ($self) = @_;
    return $self->new(type => ASTType::NULL);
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

1;
