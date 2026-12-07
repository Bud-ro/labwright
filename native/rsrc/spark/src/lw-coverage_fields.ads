with Lw.Rows; use Lw.Rows;

package Lw.Coverage_Fields with
  Pure
is

   type Field_Kind is (Undecoded_Field, Rows_Field);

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
        when T_Digest => 1,
        when T_Version => 1,
        when T_Save_Record => 4,
        when T_History => 2,
        when T_Font_Table => 1,
        when T_Type_Ref => 1,
        when T_Image => 3,
        when T_Picture => 1,
        when T_Code => 1,
        when T_Tag_Store => 2,
        when T_Tag_Entry => 1,
        when T_Print => 7,
        when T_Metafile => 3,
        when T_Metafile_Record => 1,
        when T_Text_Record => 3,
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
             when 1 => (Undecoded_Field, 36, T_Type),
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
             when 1 => (Undecoded_Field, 36, T_Digest),
             when others => (Undecoded_Field, 0, T_Digest)),
        when T_Version =>
          (case K is
             when 1 => (Undecoded_Field, 28, T_Version),
             when others => (Undecoded_Field, 0, T_Version)),
        when T_Save_Record =>
          (case K is
             when 1 => (Undecoded_Field, 56, T_Save_Record),
             when 2 => (Undecoded_Field, 64, T_Save_Record),
             when 3 => (Undecoded_Field, 72, T_Save_Record),
             when 4 => (Undecoded_Field, 88, T_Save_Record),
             when others => (Undecoded_Field, 0, T_Save_Record)),
        when T_History =>
          (case K is
             when 1 => (Undecoded_Field, 36, T_History),
             when 2 => (Undecoded_Field, 44, T_History),
             when others => (Undecoded_Field, 0, T_History)),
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
             when 1 => (Undecoded_Field, 24, T_Image),
             when 2 => (Undecoded_Field, 32, T_Image),
             when 3 => (Undecoded_Field, 48, T_Image),
             when others => (Undecoded_Field, 0, T_Image)),
        when T_Picture =>
          (case K is
             when 1 => (Undecoded_Field, 56, T_Picture),
             when others => (Undecoded_Field, 0, T_Picture)),
        when T_Code =>
          (case K is
             when 1 => (Undecoded_Field, 24, T_Code),
             when others => (Undecoded_Field, 0, T_Code)),
        when T_Tag_Store =>
          (case K is
             when 1 => (Rows_Field, 20, T_Tag_Entry),
             when 2 => (Undecoded_Field, 28, T_Tag_Store),
             when others => (Undecoded_Field, 0, T_Tag_Store)),
        when T_Tag_Entry =>
          (case K is
             when 1 => (Undecoded_Field, 8, T_Tag_Entry),
             when others => (Undecoded_Field, 0, T_Tag_Entry)),
        when T_Print =>
          (case K is
             when 1 => (Undecoded_Field, 56, T_Print),
             when 2 => (Undecoded_Field, 64, T_Print),
             when 3 => (Undecoded_Field, 72, T_Print),
             when 4 => (Undecoded_Field, 80, T_Print),
             when 5 => (Undecoded_Field, 88, T_Print),
             when 6 => (Undecoded_Field, 96, T_Print),
             when 7 => (Undecoded_Field, 104, T_Print),
             when others => (Undecoded_Field, 0, T_Print)),
        when T_Metafile =>
          (case K is
             when 1 => (Undecoded_Field, 80, T_Metafile),
             when 2 => (Rows_Field, 88, T_Metafile_Record),
             when 3 => (Undecoded_Field, 96, T_Metafile),
             when others => (Undecoded_Field, 0, T_Metafile)),
        when T_Metafile_Record =>
          (case K is
             when 1 => (Undecoded_Field, 4, T_Metafile_Record),
             when others => (Undecoded_Field, 0, T_Metafile_Record)),
        when T_Text_Record =>
          (case K is
             when 1 => (Undecoded_Field, 24, T_Text_Record),
             when 2 => (Undecoded_Field, 32, T_Text_Record),
             when 3 => (Undecoded_Field, 40, T_Text_Record),
             when others => (Undecoded_Field, 0, T_Text_Record)),
        when others => (Undecoded_Field, 0, T));

end Lw.Coverage_Fields;
