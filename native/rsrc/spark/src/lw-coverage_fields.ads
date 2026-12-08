with Lw.Rows;       use Lw.Rows;
with Lw.Row_Places; use Lw.Row_Places;

package Lw.Coverage_Fields with
  Pure
is

   type Field_Kind is (Undecoded_Field, Classed_Field, Rows_Field);

   type Coverage_Field is record
      Kind  : Field_Kind;
      Slot  : Natural;
      Child : Table_Id;
   end record;

   type Coverage_List is array (Positive range <>) of Coverage_Field;

   Max_Fields : constant := 4;

   subtype Field_Count is Natural range 0 .. Max_Fields;

   type Coverage_Desc is record
      Count : Field_Count;
      Items : Coverage_List (1 .. Max_Fields);
   end record;

   function Undecoded (Slot : Natural) return Coverage_Field is ((Undecoded_Field, Slot, T_Word));

   function Classed (Slot : Natural) return Coverage_Field is ((Classed_Field, Slot, T_Word));

   function Rows (Slot : Natural; Child : Table_Id) return Coverage_Field is ((Rows_Field, Slot, Child));

   function Pack (L : Coverage_List) return Coverage_Desc is
     ((Count => L'Length,
       Items => [for K in 1 .. Max_Fields => (if K <= L'Length then L (L'First + K - 1) else Undecoded (0))]))
   with Pre => L'Length <= Max_Fields and then L'First = 1;

   function Fields (T : Table_Id) return Coverage_Desc is
     (case T is
        when T_Data_Space =>
          Pack ([Rows (Data_Space_Slot (F_Slots), T_Data_Slot), Undecoded (Data_Space_Slot (F_Rest))]),
        when T_Data_Slot => Pack ([1 => Undecoded (Data_Slot_Slot (F_Before))]),
        when T_Link_List => Pack ([Rows (Link_List_Slot (F_Links), T_Link), Undecoded (Link_List_Slot (F_Rest))]),
        when T_Link => Pack ([1 => Rows (Link_Slot (F_Parts), T_Link_Part)]),
        when T_Link_Part => Pack ([1 => Undecoded (Link_Part_Slot (F_Skipped))]),
        when T_Text_Block => Pack ([1 => Undecoded (Text_Block_Slot (F_Rest))]),
        when T_Number_Block => Pack ([1 => Undecoded (Number_Block_Slot (F_Rest))]),
        when T_Digest =>
          Pack ([Classed (Digest_Slot (F_Digest)), Classed (Digest_Slot (F_Second)), Classed (Digest_Slot (F_Third)),
                 Undecoded (Digest_Slot (F_Rest))]),
        when T_Version => Pack ([1 => Undecoded (Version_Slot (F_Rest))]),
        when T_Save_Record =>
          Pack ([Classed (Save_Record_Slot (F_Digest96)), Classed (Save_Record_Slot (F_Digest144)),
                 Undecoded (Save_Record_Slot (F_Tail))]),
        when T_Font_Table => Pack ([1 => Undecoded (Font_Table_Slot (F_Rest))]),
        when T_Type_Ref => Pack ([1 => Undecoded (Type_Ref_Slot (F_Rest))]),
        when T_Image =>
          Pack ([Undecoded (Image_Slot (F_Head)), Classed (Image_Slot (F_Pixels)), Undecoded (Image_Slot (F_Trailer))]),
        when T_Picture => Pack ([1 => Undecoded (Picture_Slot (F_Rest))]),
        when T_Code => Pack ([Rows (Code_Slot (F_Regions), T_Code_Region), Undecoded (Code_Slot (F_Image))]),
        when T_Code_Region => Pack ([1 => Classed (Code_Region_Slot (F_Bytes))]),
        when T_Tag_Store =>
          Pack ([Rows (Tag_Store_Slot (F_Entries), T_Tag_Entry), Undecoded (Tag_Store_Slot (F_Rest))]),
        when T_Tag_Entry => Pack ([Rows (Tag_Entry_Slot (F_Variant), T_Variant), Undecoded (Tag_Entry_Slot (F_Value))]),
        when T_Variant =>
          Pack ([Rows (Variant_Slot (F_Pool), T_Type_Pool), Classed (Variant_Slot (F_Classed)),
                 Rows (Variant_Slot (F_Edits), T_Icon_Edit), Rows (Variant_Slot (F_Attributes), T_Variant)]),
        when T_Icon_Edit =>
          Pack ([Classed (Icon_Edit_Slot (F_Composite)), Rows (Icon_Edit_Slot (F_Layers), T_Icon_Layer)]),
        when T_Icon_Layer =>
          Pack ([Classed (Icon_Layer_Slot (F_Pixels)), Classed (Icon_Layer_Slot (F_Mask)),
                 Classed (Icon_Layer_Slot (F_Picture))]),
        when T_Metafile =>
          Pack ([Undecoded (Metafile_Slot (F_Header_Rest)), Rows (Metafile_Slot (F_Records), T_Metafile_Record),
                 Undecoded (Metafile_Slot (F_Rest))]),
        when T_Metafile_Record =>
          Pack ([Undecoded (Metafile_Record_Slot (F_Parameters)), Classed (Metafile_Record_Slot (F_Bitmap_Info)),
                 Classed (Metafile_Record_Slot (F_Bits)), Classed (Metafile_Record_Slot (F_Windows_Metafile))]),
        when T_C_Heap => Pack ([1 => Classed (C_Heap_Slot (F_Stream))]),
        when others => Pack ([]));

end Lw.Coverage_Fields;
