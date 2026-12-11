with Law_Kit; use Law_Kit;

package Declared_Laws is

   procedure Save_Stage_Named (C : in out Context);

   procedure Version_Stages (C : in out Context);

   procedure Libn_Clean (C : in out Context);

   procedure Link_Lists_Walked (C : in out Context);

   procedure Vins_Directory (C : in out Context);

   procedure Bfal_Records_Framed (C : in out Context);

   procedure Hbuf_Texts (C : in out Context);
   procedure Fpts_Tag_Stores (C : in out Context);
   procedure Code_Forms (C : in out Context);
   procedure Code_Image_Words (C : in out Context);
   procedure Code_Regions_Framed (C : in out Context);
   procedure Code_Fixups_In_Their_Region (C : in out Context);
   procedure Code_Call_Fixups (C : in out Context);
   procedure Code_Fixup_Kinds (C : in out Context);
   procedure Code_Lists_Framed (C : in out Context);
   procedure Code_List_Heads (C : in out Context);
   procedure Code_List_Closings (C : in out Context);
   procedure Code_List_Trailers (C : in out Context);

   Pins_Code_Forms : constant String := "code_image=1;code_regions=9781;code_lists=559";
   Pins_Code_Image_Words : constant String := "0x0=1";
   Pins_Code_List_Heads : constant String := "0x0=133;0x3=82;0x103=344";
   Pins_Code_List_Closings : constant String := "0x20000=2;0x20007=427;0xffffffff=130";
   Pins_Code_List_Trailers : constant String := "0x10=242;0x11=289;0x21=3;0x30=25";
   Pins_Code_Fixup_Kinds : constant String := "0x1=250004;0x2=278866;0x101=1485;0x108=1190;0x10a=1190;0x10c=1190;0x10d=1190";

   procedure Gcdi_Scopes_Nest (C : in out Context);

   procedure First_Digests_Of_Nothing (C : in out Context);

   Pins_First_Digests_Of_Nothing : constant String := "BDPW=9200;LVSR=10146";

   procedure Print_Words (C : in out Context);

   procedure History_Words (C : in out Context);

   procedure Save_Record_Words (C : in out Context);

   Pins_Print_Words : constant String :=
     "unknown108=0x0=4121;unknown108=0x100=1;unknown12=0x0=4094;unknown12=0x1=1;unknown12=0x1000000=2" &
     ";unknown12=0x2=15;unknown12=0x4=7;unknown12=0x6=3;unknown36=0x0=1;unknown36=0x2000=1" &
     ";unknown36=0x8000000=1;unknown36=0x8004e00=2190;unknown36=0x9004e00=558;unknown36=0x90c4e00=10" &
     ";unknown36=0xb044e00=1;unknown36=0xc60d6e00=3;unknown36=0xcf096e00=96;unknown36=0xcf0d2000=364" &
     ";unknown36=0xcf0d6e00=728;unknown36=0xcf0dee00=169;unknown40=0x10=1;unknown40=0x2=4121" &
     ";unknown44=0x0=4115;unknown44=0x1=7;unknown4=0x1=4048;unknown4=0x1000000=74;unknown76=0x0=4102" &
     ";unknown76=0x40000000=18;unknown76=0x4800=1;unknown76=0xebebebeb=1;unknown80=0x0=4102" &
     ";unknown80=0x3f800000=18;unknown80=0xda020000=1;unknown80=0xebebebeb=1;unknown84=0x0=4102" &
     ";unknown84=0x1002802=1;unknown84=0x3f800000=18;unknown84=0xebebebeb=1;unknown88=0x0=4102" &
     ";unknown88=0x3f800000=18;unknown88=0x64000000=1;unknown88=0xebebebeb=1;unknown8=0x0=4094" &
     ";unknown8=0x1=26;unknown8=0x1000000=2";

   Pins_History_Words : constant String :=
     "unknown16=0x0=9920;unknown16=0x3=12;unknown16=0x4=212;unknown16=0x5=3;unknown36=0x0=9920" &
     ";unknown36=0x2=3;unknown36=0x4=8;unknown36=0x5=82;unknown36=0x6=132;unknown36=0x7=1;unknown36=0xe=1";

   Pins_Save_Record_Words : constant String :=
     "unknown40=0x0=10098;unknown40=0x41475046=4;unknown40=0x424f5942=34;unknown40=0x54434950=3" &
     ";unknown40=0x54505341=2;unknown40=0x78514144=6;unknown48=0x0=10100;unknown48=0x1=2" &
     ";unknown48=0x11008000=2;unknown48=0x1250c001=2;unknown48=0x140c000=1;unknown48=0x1881c008=1" &
     ";unknown48=0x1931c000=1;unknown48=0x1950c126=1;unknown48=0x2=3;unknown48=0xf6181=34";

   procedure Save_Record_Tails (C : in out Context);
   procedure Save_Record_Guids (C : in out Context);
   procedure Save_Record_Digests (C : in out Context);
   procedure Save_Record_Tail_Words (C : in out Context);

   Pins_Save_Record_Tails : constant String :=
     "save_tail_none=1;save_tail_words=130;save_tail_guid=1052;save_tail_guid_byte=60;save_tail_guid_words=318"
     & ";save_tail_digest=8586";
   Guid_Kind_Names : constant String := "zero,little_endian_version_4,big_endian_version_4,other,";
   Pins_Save_Record_Guids : constant String :=
     "zero=553;little_endian_version_4=29534;big_endian_version_4=212;other=11";
   Digest_Kind_Names : constant String := "of_nothing,zero,other,";
   Pins_Save_Record_Digests : constant String := "of_nothing=7408;zero=416;other=762";
   Pins_Save_Record_Tail_Words : constant String :=
     "unknown112=0x0=4580;unknown112=0x1000=5385;unknown112=0x4000=182;unknown116=0x0=10121;unknown116=0x1=9"
     & ";unknown116=0x2=3;unknown116=0x4=3;unknown116=0xffffffe3=2;unknown116=0xfffffffd=1;unknown116=0xfffffffe=1"
     & ";unknown116=0xffffffff=7;unknown136=0x0=2153;unknown136=0x1=56;unknown136=0x1000000=6948"
     & ";unknown136=0x2000000=990;unknown140=0x0=1634;unknown140=0xfcfcfcfc=1;unknown140=0xffffffff=8512";

   procedure Metafile_Bitmaps_Framed (C : in out Context);

   Pins_Metafile_Bitmaps_Framed : constant String := "76=18;81=5";

   procedure Metafile_Comments_Framed (C : in out Context);

   procedure Metafile_Records_In_Words (C : in out Context);

   Pins_Metafile_Records_In_Words : constant String :=
     "9=10;10=5;11=5;14=11;17=5;18=6;19=6;20=6;24=12;25=12;37=52;38=6;48=11;49=6;75=41";

   procedure Text_Record_Words (C : in out Context);

   Pins_Text_Record_Words : constant String :=
     "unknown0=0x0=3831;unknown0=0x200=916;unknown0=0x400=248;unknown0=0x600=756;unknown0=0x8000=175;unknown0=0x8200=139;unknown0=0x8400=28;unknown0=0x8600=244;unknown0=0x20000=1;unknown44=0x0=5844;unknown44=0x1=179;unknown44=0x2=205;unknown44=0x3=18;unknown44=0x4=6;unknown44=0x5=24;unknown44=0x6=11;unknown44=0x7=8;unknown44=0x8=23;unknown44=0x9=4;unknown44=0xa=2;unknown44=0xb=4;unknown44=0xc=1;unknown44=0xd=3;unknown44=0xf=1;unknown44=0x13=1;unknown44=0x17=1;unknown44=0x1e=1;unknown44=0x40=2;unknown52=0x0=6338;unknown56=0x0=6338;unknown60=0x0=6338;unknown64=0x0=5821;unknown64=0x1=272;unknown64=0x2=201;unknown64=0x3=27;unknown64=0x7=13;unknown64=0x8=4;unknown68=0x0=6128;unknown68=0x5eff12=1;unknown68=0xff0000=14;unknown68=0x1000006=3;unknown68=0x100000c=192";

   procedure Image_Lengths_Follow (C : in out Context);

   procedure Image_Words (C : in out Context);

   Pins_Image_Words : constant String :=
     "unknown16=0x1d=18980;unknown16=0x28=23;unknown40=0xffffff=19003;unknown44=0x0=18593;unknown44=0xff=410" &
     ";unknown46=0x0=18999;unknown46=0x8000=4";

   procedure Small_Sections_Hold (C : in out Context);

   Pins_Small_Sections_Hold : constant String := "FLAG=46;GCPR=4971;HLPU=100;HLPW=98;HLPX=159;PALM=54";

   procedure Lpth_Paths (C : in out Context);
   procedure Link_Words_By_Slot (C : in out Context);
   procedure Link_Guids (C : in out Context);

   Pins_Lpth_Paths : constant String := "0=9;1=87";

   procedure Path_Sections (C : in out Context);

   procedure Rtmp_Paths (C : in out Context);

   procedure String_List_Sections (C : in out Context);

   procedure Fprt_Rectangles (C : in out Context);

   procedure Gtmi_Pairs (C : in out Context);

   procedure Hbin_Entries (C : in out Context);

   procedure Vims_Pairs (C : in out Context);

   procedure Directory_Members (C : in out Context);

   procedure Tag_Values_Framed (C : in out Context);

   Pins_Tag_Values_Framed : constant String := "tag_value_self_length=2";

   procedure Variant_Versions (C : in out Context);

   Variant_Version_Names : constant String := "other_major,saving_major,";

   Pins_Variant_Versions : constant String := "saving_major=23440";

   procedure Icon_Edits_Framed (C : in out Context);

   Icon_Value_Names : constant String := "framed,classed,";

   Pins_Icon_Edits_Framed : constant String := "classed=145;framed=4540";

   procedure Icon_Layer_Forms (C : in out Context);

   Pins_Icon_Layer_Forms : constant String := "icon_picture_masked=11687;icon_picture_pixmap=868;icon_picture_other=90";

   procedure Icon_Edit_Layer_Counts (C : in out Context);

   Pins_Icon_Edit_Layer_Counts : constant String := "0=19;1=449;2=1872;3=1069;4=680;5=297;6=91;7=36;8=15;9=2;10=6;11=4";

   procedure Variant_Strings_Classed (C : in out Context);

   Variant_String_Names : constant String := "text,classed,framed,";

   Pins_Variant_Strings_Classed : constant String := "classed=4258;text=4818;framed=4540";

   procedure Variant_Type_Counts (C : in out Context);

   Pins_Variant_Type_Counts : constant String := "1=21927;2=1510;8=2;9=1";

   procedure Variant_Attribute_Counts (C : in out Context);

   Pins_Variant_Attribute_Counts : constant String := "0=22981;1=201;2=112;3=116;4=27;11=3";

   procedure Str_Sections_Framed (C : in out Context);

   Pins_Str_Sections_Framed : constant String := "opaque=25;text_block=54;variant=459";

   procedure Str_Pascal_Strings (C : in out Context);

   Pins_Str_Pascal_Strings : constant String := "1=27;2=27";

   Pins_Version_Stages : constant String := "0x20=22;0x21=9;0x23=3;0x60=6;0x80=31941;0x82=48";

end Declared_Laws;
