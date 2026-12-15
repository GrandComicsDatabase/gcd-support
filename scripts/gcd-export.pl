#!/usr/bin/env perl

use strict;
use warnings;

use POSIX qw/strftime/;

#
# Constants.  Avoiding 'use constant' because it doesn't interpolate easily
# into strings.  Code should treat these as constants, however.
#

my $DB = '';
my $DBHOST = '';
my $DBUSER = '';
my $DATA_DIR = '';

my $DATE = strftime('%Y-%m-%d', localtime);

# Tables that don't contain deleted data
my $PUBLIC_SUPPORT_TABLES =
  'stddata_country stddata_language stddata_script ' .
  'gcd_story_type gcd_reprint ' .
  'gcd_brand_emblem_group gcd_brand_use ' .
  'gcd_series_bond gcd_series_bond_type gcd_series_publication_type ' .
  'taggit_tag django_content_type gcd_name_type ' .
  'gcd_relation_type gcd_school gcd_degree gcd_membership_type ' .
  'gcd_non_comic_work_role gcd_non_comic_work_type gcd_non_comic_work_year ' .
  'gcd_feature_type gcd_feature_relation_type gcd_feature_logo_2_feature_name ' .
  'gcd_credit_type gcd_story_feature_logo gcd_story_feature_name ' .
  'gcd_biblio_entry gcd_creator_relation_creator_name ' .
  'gcd_creator_signature gcd_feature_relation gcd_issue_indicia_printer ' .
  'gcd_character_relation gcd_character_relation_type ' .
  'gcd_group_relation gcd_group_relation_type ' .
  'gcd_group_membership gcd_group_membership_type ' .
  'gcd_character_role gcd_story_character_group ' .
  'gcd_story_universe gcd_issue_brand_emblem ' . 
  'gcd_story_arc_relation_type gcd_story_arc_relation gcd_story_story_arc';

# Tables with deleted data which will be filtered out in the dump
# using $PUBLIC_DATA_WHERE
my $PUBLIC_DATA_TABLES =
  'gcd_publisher gcd_brand_group gcd_brand gcd_indicia_publisher gcd_series ' .
  'gcd_issue gcd_story gcd_story_credit ' .
  'gcd_feature gcd_feature_detail_name gcd_feature_logo ' .
  'gcd_award gcd_received_award ' . 
  'gcd_creator gcd_creator_art_influence gcd_creator_degree ' .
  'gcd_creator_membership gcd_creator_name_detail gcd_creator_non_comic_work ' .
  'gcd_creator_relation gcd_creator_school ' .
  'gcd_indicia_printer gcd_issue_credit gcd_printer ' .
  'gcd_character_name_detail gcd_character gcd_group gcd_universe gcd_multiverse ' .
  'gcd_group_name_detail gcd_story_character gcd_group_character ' .
  'gcd_story_arc';

my $PUBLIC_DATA_WHERE = 'deleted=0';

# Needed to extract just the public data from stddata_date
my $PUBLIC_DATES_WHERE = 'id in (select birth_date_id from gcd_creator) ' .
  'or id in (select death_date_id from gcd_creator)';

# Needed to remove the keywords use in mycomics
my $PUBLIC_TAGGED_ITEMS_WHERE = 'content_type_id NOT IN (SELECT id FROM ' . 
  'django_content_type WHERE app_label = "mycomics")';

#
# Functions.
#

sub do_dump {
    my $tmp_sql = shift;     # Temporary filename for dump output
    my $zip_name = shift;    # Name to pass to zip (must not end in .zip!)
    my $link_name = shift;   # Name of the 'current' symlink
    my $extra = shift || ''; # Extra options to mysqldump

    my $file_name = "$zip_name.zip";

    my $dump_prefix = "mysqldump --no-tablespaces -u$DBUSER -h$DBHOST $DB";
    my @commands = (
        "$dump_prefix $extra $PUBLIC_SUPPORT_TABLES > $tmp_sql",
        "$dump_prefix $extra $PUBLIC_DATA_TABLES " .
          "--where $PUBLIC_DATA_WHERE >> $tmp_sql",
        "$dump_prefix $extra --skip-lock-tables stddata_date " .
          "--where '$PUBLIC_DATES_WHERE' >> $tmp_sql",
	"$dump_prefix $extra --skip-lock-tables taggit_taggeditem " .
	  "--where '$PUBLIC_TAGGED_ITEMS_WHERE' >> $tmp_sql",
        "zip -j $zip_name $tmp_sql",
    );

    for my $cmd (@commands) {
        print "Running '$cmd'\n";
        undef $!;
        if (system($cmd)) {
            if ($? == -1) {
                die "'$cmd' failed to execute: $!\n";
            } elsif ($? & 127) {
                die sprintf("'$cmd' died with signal %d, %s coredump\n",
                            ($? & 127), ($? & 128) ? 'with' : 'without');
            }
            die sprintf("'$cmd' failed exit status %d\n", $? >> 8);
        }
    }

    if (-l $link_name) {
        unlink($link_name) or die "Cannot unlink '$link_name': $!\n";
    }

    symlink($file_name, $link_name)
      or die "Cannot symlink file '$file_name' to '$link_name': $!\n";
    unlink($tmp_sql) or die "Cannot unlink '$tmp_sql': $!\n";
}

sub convert_dump {
    my $tmp_sql = shift;     # Temporary filename for dump output
    my $zip_name = shift;    # Name to pass to zip (must not end in .zip!)
    my $link_name_sql = shift;   # Name of the 'current' symlink for sql
    my $link_name = shift;   # Name of the 'current' symlink
    my $extra = shift || ''; # Extra options to mysqldump

    my $file_name = "$zip_name.zip";

    my @commands = (
        "unzip $link_name_sql -d /tmp/",
	"/var/deployment/gcd-support/scripts/mysql2sqlite $tmp_sql.sql | sqlite3 $tmp_sql.db",
        "zip -j $zip_name $tmp_sql.db",
    );

    for my $cmd (@commands) {
        print "Running '$cmd'\n";
        undef $!;
        if (system($cmd)) {
            if ($? == -1) {
                die "'$cmd' failed to execute: $!\n";
            } elsif ($? & 127) {
                die sprintf("'$cmd' died with signal %d, %s coredump\n",
                            ($? & 127), ($? & 128) ? 'with' : 'without');
            }
            die sprintf("'$cmd' failed exit status %d\n", $? >> 8);
        }
    }

    if (-l $link_name) {
        unlink($link_name) or die "Cannot unlink '$link_name': $!\n";
    }

    symlink($file_name, $link_name)
      or die "Cannot symlink file '$file_name' to '$link_name_sql': $!\n";
    unlink("$tmp_sql.sql") or die "Cannot unlink '$tmp_sql.sql': $!\n";
    unlink("$tmp_sql.db") or die "Cannot unlink '$tmp_sql.db': $!\n";
}

sub main {
    # Standard dumps
    do_dump("/tmp/$DATE.sql", "$DATA_DIR/$DATE", "$DATA_DIR/current.zip");

    # Wait a minute between dumps.
    sleep(60);

    convert_dump("/tmp/$DATE", "$DATA_DIR/$DATE-sqlite", "$DATA_DIR/current.zip", "$DATA_DIR/current_sqlite.zip", );
};

main();

