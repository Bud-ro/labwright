with Lw.Rows; use Lw.Rows;

package Lw.Coverage_Fields with
  Pure
is

   type Field_Kind is (Undecoded_Field, Classed_Field, Rows_Field);

   type Coverage_Field is record
      Kind   : Field_Kind;
      Offset : Natural;
      Child  : Table_Id;
   end record;

   function Field_Count (T : Table_Id) return Natural is
     (case T is
        when T_Opaque => 1,
        when T_Heap => 1,
        when T_Type_Pool => 1,
        when T_Type => 1,
        when T_Heap_Types => 1,
        when T_Data_Space => 2,
        when T_Data_Slot => 1,
        when T_Link_List => 2,
        when T_Link => 1,
        when T_Link_Part => 1,
        when T_Text_Block => 1,
        when T_Number_Block => 1,
        when T_Digest => 4,
        when T_Version => 1,
        when T_Save_Record => 3,
        when T_Font_Table => 1,
        when T_Type_Ref => 1,
        when T_Image => 3,
        when T_Picture => 1,
        when T_Code => 2,
        when T_Code_Region => 1,
        when T_Tag_Store => 2,
        when T_Tag_Entry => 2,
        when T_Variant => 4,
        when T_Icon_Edit => 2,
        when T_Icon_Layer => 3,
        when T_Metafile => 3,
        when T_Metafile_Record => 3,
        when others => 0);

   function Field_At (T : Table_Id; K : Positive) return Coverage_Field is
     (case T is
        when T_Opaque =>
          (case K is
             when 1 => (Undecoded_Field, 0, T_Opaque),
             when others => (Undecoded_Field, 0, T_Opaque)),
        when T_Heap =>
          (case K is
             when 1 => (Undecoded_Field, 12, T_Heap),
             when others => (Undecoded_Field, 0, T_Heap)),
        when T_Type_Pool =>
          (case K is
             when 1 => (Rows_Field, 4, T_Type),
             when others => (Undecoded_Field, 0, T_Type_Pool)),
        when T_Type =>
          (case K is
             when 1 => (Undecoded_Field, 48, T_Type),
             when others => (Undecoded_Field, 0, T_Type)),
        when T_Heap_Types =>
          (case K is
             when 1 => (Undecoded_Field, 28, T_Heap_Types),
             when others => (Undecoded_Field, 0, T_Heap_Types)),
        when T_Data_Space =>
          (case K is
             when 1 => (Rows_Field, 4, T_Data_Slot),
             when 2 => (Undecoded_Field, 12, T_Data_Space),
             when others => (Undecoded_Field, 0, T_Data_Space)),
        when T_Data_Slot =>
          (case K is
             when 1 => (Undecoded_Field, 4, T_Data_Slot),
             when others => (Undecoded_Field, 0, T_Data_Slot)),
        when T_Link_List =>
          (case K is
             when 1 => (Rows_Field, 28, T_Link),
             when 2 => (Undecoded_Field, 36, T_Link_List),
             when others => (Undecoded_Field, 0, T_Link_List)),
        when T_Link =>
          (case K is
             when 1 => (Rows_Field, 4, T_Link_Part),
             when others => (Undecoded_Field, 0, T_Link)),
        when T_Link_Part =>
          (case K is
             when 1 => (Undecoded_Field, 20, T_Link_Part),
             when others => (Undecoded_Field, 0, T_Link_Part)),
        when T_Text_Block =>
          (case K is
             when 1 => (Undecoded_Field, 40, T_Text_Block),
             when others => (Undecoded_Field, 0, T_Text_Block)),
        when T_Number_Block =>
          (case K is
             when 1 => (Undecoded_Field, 28, T_Number_Block),
             when others => (Undecoded_Field, 0, T_Number_Block)),
        when T_Digest =>
          (case K is
             when 1 => (Classed_Field, 12, T_Digest),
             when 2 => (Classed_Field, 20, T_Digest),
             when 3 => (Classed_Field, 28, T_Digest),
             when 4 => (Undecoded_Field, 36, T_Digest),
             when others => (Undecoded_Field, 0, T_Digest)),
        when T_Version =>
          (case K is
             when 1 => (Undecoded_Field, 28, T_Version),
             when others => (Undecoded_Field, 0, T_Version)),
        when T_Save_Record =>
          (case K is
             when 1 => (Classed_Field, 84, T_Save_Record),
             when 2 => (Classed_Field, 120, T_Save_Record),
             when 3 => (Undecoded_Field, 128, T_Save_Record),
             when others => (Undecoded_Field, 0, T_Save_Record)),
        when T_Font_Table =>
          (case K is
             when 1 => (Undecoded_Field, 20, T_Font_Table),
             when others => (Undecoded_Field, 0, T_Font_Table)),
        when T_Type_Ref =>
          (case K is
             when 1 => (Undecoded_Field, 16, T_Type_Ref),
             when others => (Undecoded_Field, 0, T_Type_Ref)),
        when T_Image =>
          (case K is
             when 1 => (Undecoded_Field, 40, T_Image),
             when 2 => (Classed_Field, 48, T_Image),
             when 3 => (Undecoded_Field, 56, T_Image),
             when others => (Undecoded_Field, 0, T_Image)),
        when T_Picture =>
          (case K is
             when 1 => (Undecoded_Field, 56, T_Picture),
             when others => (Undecoded_Field, 0, T_Picture)),
        when T_Code =>
          (case K is
             when 1 => (Rows_Field, 44, T_Code_Region),
             when 2 => (Undecoded_Field, 68, T_Code),
             when others => (Undecoded_Field, 0, T_Code)),
        when T_Code_Region =>
          (case K is
             when 1 => (Classed_Field, 4, T_Code_Region),
             when others => (Undecoded_Field, 0, T_Code_Region)),
        when T_Tag_Store =>
          (case K is
             when 1 => (Rows_Field, 20, T_Tag_Entry),
             when 2 => (Undecoded_Field, 28, T_Tag_Store),
             when others => (Undecoded_Field, 0, T_Tag_Store)),
        when T_Tag_Entry =>
          (case K is
             when 1 => (Rows_Field, 8, T_Variant),
             when 2 => (Undecoded_Field, 16, T_Tag_Entry),
             when others => (Undecoded_Field, 0, T_Tag_Entry)),
        when T_Variant =>
          (case K is
             when 1 => (Rows_Field, 8, T_Type_Pool),
             when 2 => (Classed_Field, 32, T_Variant),
             when 3 => (Rows_Field, 40, T_Icon_Edit),
             when 4 => (Rows_Field, 48, T_Variant),
             when others => (Undecoded_Field, 0, T_Variant)),
        when T_Icon_Edit =>
          (case K is
             when 1 => (Classed_Field, 40, T_Icon_Edit),
             when 2 => (Rows_Field, 48, T_Icon_Layer),
             when others => (Undecoded_Field, 0, T_Icon_Edit)),
        when T_Icon_Layer =>
          (case K is
             when 1 => (Classed_Field, 60, T_Icon_Layer),
             when 2 => (Classed_Field, 68, T_Icon_Layer),
             when 3 => (Classed_Field, 76, T_Icon_Layer),
             when others => (Undecoded_Field, 0, T_Icon_Layer)),
        when T_Metafile =>
          (case K is
             when 1 => (Undecoded_Field, 80, T_Metafile),
             when 2 => (Rows_Field, 88, T_Metafile_Record),
             when 3 => (Undecoded_Field, 96, T_Metafile),
             when others => (Undecoded_Field, 0, T_Metafile)),
        when T_Metafile_Record =>
          (case K is
             when 1 => (Undecoded_Field, 4, T_Metafile_Record),
             when 2 => (Classed_Field, 20, T_Metafile_Record),
             when 3 => (Classed_Field, 28, T_Metafile_Record),
             when others => (Undecoded_Field, 0, T_Metafile_Record)),
        when others => (Undecoded_Field, 0, T));

   type Value_Kind is
     (Value_Unknown, Value_Number, Value_Flag, Value_Color, Value_Enum, Value_Ordinal,
      Value_Coordinate, Value_Size, Value_Point, Value_Packed_Text, Value_Rect, Value_F64,
      Value_Oid, Value_Text, Value_String_Table, Value_Path, Value_Flattened, Value_Wire_Table,
      No_Attribute);

   function Attribute_Value (Key : U32) return Value_Kind is
     (case Key is
        when 16#0001_0024# | 16#0001_0044# | 16#0001_0064# | 16#0003_0015# | 16#0003_0019# | 16#0003_0025#
          | 16#0003_0056# | 16#0003_0057# | 16#0003_0058# | 16#0004_1019# | 16#0004_1022# | 16#0004_1025#
          | 16#0004_1049# | 16#0004_1055# | 16#0004_108D# | 16#0004_10E1# | 16#0004_1110# | 16#0004_1114#
          | 16#0004_1118# | 16#0004_111F# | 16#0004_112D# | 16#0004_114E# | 16#0004_11EA# | 16#0004_11EB#
          | 16#0004_1205# | 16#0004_1215# | 16#0004_1216# | 16#0004_1217# | 16#0004_154B# => Value_Unknown,
        when 16#0000_0019# | 16#0000_0023# | 16#0000_0029# | 16#0000_002E# | 16#0000_0043# | 16#0000_0048#
          | 16#0000_0051# | 16#0000_005E# | 16#0000_0061# | 16#0000_0089# | 16#0000_008D# | 16#0000_0097#
          | 16#0000_009A# | 16#0000_009F# | 16#0000_00C0# | 16#0000_00C9# | 16#0000_00CB# | 16#0000_00DA#
          | 16#0000_00DD# | 16#0000_00E9# | 16#0000_00EA# | 16#0000_0106# | 16#0000_0114# | 16#0000_0115#
          | 16#0000_0120# | 16#0000_0127# | 16#0000_012D# | 16#0000_0144# | 16#0000_017B# | 16#0000_01B8#
          | 16#0000_01C0# | 16#0000_01C1# | 16#0000_01C2# | 16#0000_01C3# | 16#0000_0232# | 16#0000_025A#
          | 16#0000_025C# | 16#0000_025D# | 16#0000_0263# | 16#0000_0266# => Value_Number,
        when 16#0000_0059# | 16#0000_005A# | 16#0000_0271# | 16#0000_0277# | 16#0000_0280# | 16#0000_028F#
          | 16#0000_0291# => Value_Flag,
        when 16#0000_0020# | 16#0000_0021# | 16#0000_0024# | 16#0000_0028# | 16#0000_002A# | 16#0000_002B#
          | 16#0000_006F# | 16#0000_0119# => Value_Color,
        when 16#0000_00AF# | 16#0000_00DF# | 16#0000_0128# | 16#0000_0254# | 16#0000_0255# | 16#0000_027E#
          | 16#0000_027F# | 16#0000_0286# => Value_Enum,
        when 16#0000_003A# | 16#0000_0044# | 16#0000_004D# | 16#0000_0072# | 16#0000_008A# | 16#0000_0090#
          | 16#0000_00CE# | 16#0000_00DC# | 16#0000_00DE# | 16#0000_00E0# | 16#0000_00E8# | 16#0000_013A#
          | 16#0000_0158# | 16#0000_0159# | 16#0000_015A# | 16#0000_015B# | 16#0000_01B2# | 16#0000_01B3# => Value_Ordinal,
        when 16#0000_0000# | 16#0000_0001# | 16#0000_001F# => Value_Coordinate,
        when 16#0000_00F8# => Value_Size,
        when 16#0000_00B7# | 16#0000_00BF# | 16#0000_00CA# | 16#0000_00D0# | 16#0000_012A# | 16#0000_025E# => Value_Point,
        when 16#0000_0022# | 16#0000_0074# | 16#0000_00C4# => Value_Packed_Text,
        when 16#0000_0129# | 16#0000_0163# | 16#0000_0164# | 16#0000_0275# | 16#0001_001F# | 16#0001_0023#
          | 16#0001_0026# | 16#0001_002D# | 16#0001_004A# | 16#0001_004C# | 16#0001_005F# | 16#0001_0062#
          | 16#0001_00D6# => Value_Rect,
        when 16#0000_01F5# | 16#0000_01F6# | 16#0000_01F7# | 16#0000_01F8# | 16#0000_01F9# | 16#0000_01FA#
          | 16#0000_0220# | 16#0000_0221# | 16#0000_0222# => Value_F64,
        when 16#0002_0019# | 16#0002_001F# | 16#0002_004F# | 16#0002_0050# | 16#0002_0053# | 16#0002_0113#
          | 16#0002_01BD# | 16#0002_01CF# | 16#0002_01D0# | 16#0002_01E2# | 16#0002_0289# | 16#0002_028A# => Value_Oid,
        when 16#0001_0019# | 16#0001_0020# | 16#0001_0022# | 16#0001_0027# | 16#0001_0074# | 16#0001_00B6#
          | 16#0001_00C4# => Value_Text,
        when 16#0001_002E# => Value_String_Table,
        when 16#0001_00A4# => Value_Path,
        when 16#0000_0231# | 16#0000_026C# => Value_Flattened,
        when 16#0000_01E7# => Value_Wire_Table,
        when others => No_Attribute);

end Lw.Coverage_Fields;
