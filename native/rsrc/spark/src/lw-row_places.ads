with Lw.Rows;  use Lw.Rows;
with Lw.Store; use Lw.Store;

package Lw.Row_Places with
  Pure,
  Always_Terminates
is

   type Word_Field is (F_Value);
   type Text_Field is (F_Text);
   type Data_Space_Field is (F_Section, F_Slots, F_Rest);
   type Data_Slot_Field is (F_Entry, F_Before, F_Value);
   type Link_List_Field is (F_Section, F_Version, F_Has_Library, F_Root, F_Library, F_Words, F_Links, F_Rest);
   type Link_Field is (F_Kind, F_Parts);
   type Link_Part_Field is (F_Kind, F_Slot, F_Value, F_Extent, F_Bytes, F_Skipped);
   type Text_Block_Field is (F_Section, F_Form, F_Value, F_Text, F_Texts, F_Words, F_Slack, F_Rest);
   type Number_Block_Field is (F_Section, F_Form, F_Value, F_Words, F_Records, F_Rest);
   type Number_Record_Field is (F_Word, F_Second, F_Byte);
   type Digest_Field is (F_Section, F_Form, F_Version, F_Digest, F_Second, F_Third, F_Rest);
   type Version_Field is (F_Section, F_Version, F_Region, F_Reserved, F_Version_Text, F_Info_Text, F_Rest);
   type Save_Record_Field is
     (F_Section, F_Version, F_Status_Flags, F_Option_Flags, F_Flags12, F_State_Flags, F_Unknown28, F_Execution_System,
      F_Front_Panel_Grid, F_Block_Diagram_Grid, F_Unknown16, F_Window_Flags, F_Hidden_Buttons, F_Front_Panel_Flags,
      F_Priority, F_Vi_Type, F_Region, F_Control_Style, F_Unknown40, F_Unknown44, F_Unknown48, F_Unknown52,
      F_Unknown80, F_Digest96, F_Tail_Form, F_Unknown112, F_Unknown116, F_Unknown136, F_Unknown140, F_Unknown120,
      F_Digest144, F_Tail);
   type History_Field is
     (F_Section, F_Format_Version, F_Flags, F_Revision, F_Reserved12, F_Reserved28, F_Reserved32, F_Top, F_Left,
      F_Bottom, F_Right, F_Unknown16, F_Unknown36);
   type Font_Table_Field is (F_Section, F_Version, F_Platform, F_Predefined_Slots, F_Reserved, F_Fonts, F_Rest);
   type Font_Field is
     (F_Name_Offset, F_Size, F_Flags, F_Style, F_Weight, F_Resolved_Size, F_Metric_A, F_Metric_B, F_Name);
   type Type_Ref_Field is (F_Section, F_Form, F_Index, F_Pool, F_Rest);
   type Icon_Field is (F_Section, F_Bits, F_Pixels);
   type Image_Field is
     (F_Section, F_Form, F_Width, F_Height, F_Depth, F_Unknown16, F_Pixel_Bytes, F_Picture, F_Length12, F_Length18,
      F_Unknown40, F_Unknown44, F_Unknown46, F_Head, F_Pixels, F_Trailer);
   type Picture_Field is
     (F_Section, F_Form, F_Width, F_Height, F_Ticks_Per_Second, F_Layer_Count, F_Frame_Count, F_Play_Time,
      F_Simplicity_Profile, F_Bit_Depth, F_Colour_Type, F_Compression, F_Filter, F_Interlace, F_Reserved, F_Chunks,
      F_Rest);
   type Picture_Chunk_Field is (F_Type, F_Data);
   type Code_Field is
     (F_Section, F_Form, F_Architecture, F_Unknown0, F_Table_At, F_Unknown12, F_Unknown16, F_Unknown24, F_Unknown28,
      F_Fill, F_Trailer_Unknown4, F_Trailer_Fill, F_Counted, F_Regions, F_Imports, F_Texts, F_Entries, F_Pages,
      F_Image);
   type Code_Region_Field is (F_Offset, F_Bytes, F_Fixups);
   type Code_Import_Field is (F_Id, F_Group, F_Fixups);
   type Code_Fixup_Field is (F_Kind, F_Region, F_Offset, F_Addend);
   type Tag_Store_Field is (F_Section, F_Form, F_Framing, F_Objects, F_Entries, F_Rest);
   type Tag_Entry_Field is (F_Name, F_Variant, F_Value);
   type Variant_Field is (F_Section, F_Version, F_Pool, F_Name, F_Data, F_Classed, F_Edits, F_Attributes);
   type Icon_Edit_Field is
     (F_Version, F_Class, F_Class_Major, F_Class_Minor, F_Class_Fix, F_Class_Build, F_Unknown0, F_Unknown2,
      F_Path_Type, F_Path, F_Composite, F_Layers, F_Texts, F_Words, F_Font, F_Bytes);
   type Icon_Layer_Field is
     (F_Class, F_Class_Major, F_Class_Minor, F_Class_Fix, F_Class_Build, F_Unknown0, F_Unknown4, F_Name,
      F_Unknown_End0, F_Unknown_End1, F_Unknown_End2, F_Form, F_Top, F_Left, F_Bottom, F_Right, F_Depth, F_Unknown28,
      F_Unknown20, F_Unknown24, F_Pixels, F_Mask, F_Picture);
   type Print_Field is
     (F_Section, F_Zero0, F_Unknown4, F_Zero16, F_Zero24, F_Pixels_Per_Point, F_Margin_Top, F_Margin_Left,
      F_Margin_Bottom, F_Margin_Right, F_Half116, F_Printable_Height_Pixels, F_Printable_Width_Pixels,
      F_Printable_Height_Points, F_Printable_Width_Points, F_Printable_Height_Points_Again,
      F_Printable_Width_Points_Again, F_Unknown8, F_Unknown12, F_Unknown36, F_Unknown40, F_Unknown44, F_Unknown76,
      F_Unknown80, F_Unknown84, F_Unknown88, F_Unknown108, F_Extra);
   type Metafile_Field is
     (F_Section, F_Bounds_Left, F_Bounds_Top, F_Bounds_Right, F_Bounds_Bottom, F_Frame_Left, F_Frame_Top,
      F_Frame_Right, F_Frame_Bottom, F_Version, F_File_Bytes, F_Record_Count, F_Handle_Count, F_Reserved,
      F_Description_Length, F_Description_Offset, F_Palette_Entries, F_Device_Width, F_Device_Height,
      F_Device_Width_Mm, F_Device_Height_Mm, F_Header_Rest, F_Records, F_Rest);
   type Metafile_Record_Field is (F_Type, F_Parameters, F_Words, F_Bitmap_Info, F_Bits, F_Windows_Metafile);
   type Text_Record_Field is
     (F_Section, F_Unknown8, F_Background, F_Zero36, F_Top, F_Left, F_Bottom, F_Right, F_Unknown0, F_Unknown4,
      F_Unknown20, F_Unknown24, F_Unknown28, F_Unknown32, F_Unknown44, F_Unknown48, F_Unknown52, F_Unknown56,
      F_Unknown60, F_Unknown64, F_Unknown68, F_Runs);
   type C_Heap_Field is (F_Section, F_Records, F_Tail, F_Values);
   type Directory_Field is (F_Section, F_Unknown0, F_Version, F_Unknown12, F_Unknown16, F_Entries);
   type Directory_Entry_Field is
     (F_Id, F_Kind, F_Version, F_Unknown12, F_Unknown16, F_Unknown20, F_Unknown24, F_Unknown28, F_Name);

   function Word_Slot (F : Word_Field) return Natural is (Word_Field'Pos (F));
   function Text_Slot (F : Text_Field) return Natural is (Text_Field'Pos (F));
   function Data_Space_Slot (F : Data_Space_Field) return Natural is (Data_Space_Field'Pos (F));
   function Data_Slot_Slot (F : Data_Slot_Field) return Natural is (Data_Slot_Field'Pos (F));
   function Link_List_Slot (F : Link_List_Field) return Natural is (Link_List_Field'Pos (F));
   function Link_Slot (F : Link_Field) return Natural is (Link_Field'Pos (F));
   function Link_Part_Slot (F : Link_Part_Field) return Natural is (Link_Part_Field'Pos (F));
   function Text_Block_Slot (F : Text_Block_Field) return Natural is (Text_Block_Field'Pos (F));
   function Number_Block_Slot (F : Number_Block_Field) return Natural is (Number_Block_Field'Pos (F));
   function Number_Record_Slot (F : Number_Record_Field) return Natural is (Number_Record_Field'Pos (F));
   function Digest_Slot (F : Digest_Field) return Natural is (Digest_Field'Pos (F));
   function Version_Slot (F : Version_Field) return Natural is (Version_Field'Pos (F));
   function Save_Record_Slot (F : Save_Record_Field) return Natural is (Save_Record_Field'Pos (F));
   function History_Slot (F : History_Field) return Natural is (History_Field'Pos (F));
   function Font_Table_Slot (F : Font_Table_Field) return Natural is (Font_Table_Field'Pos (F));
   function Font_Slot (F : Font_Field) return Natural is (Font_Field'Pos (F));
   function Type_Ref_Slot (F : Type_Ref_Field) return Natural is (Type_Ref_Field'Pos (F));
   function Icon_Slot (F : Icon_Field) return Natural is (Icon_Field'Pos (F));
   function Image_Slot (F : Image_Field) return Natural is (Image_Field'Pos (F));
   function Picture_Slot (F : Picture_Field) return Natural is (Picture_Field'Pos (F));
   function Picture_Chunk_Slot (F : Picture_Chunk_Field) return Natural is (Picture_Chunk_Field'Pos (F));
   function Code_Slot (F : Code_Field) return Natural is (Code_Field'Pos (F));
   function Code_Region_Slot (F : Code_Region_Field) return Natural is (Code_Region_Field'Pos (F));
   function Code_Import_Slot (F : Code_Import_Field) return Natural is (Code_Import_Field'Pos (F));
   function Code_Fixup_Slot (F : Code_Fixup_Field) return Natural is (Code_Fixup_Field'Pos (F));
   function Tag_Store_Slot (F : Tag_Store_Field) return Natural is (Tag_Store_Field'Pos (F));
   function Tag_Entry_Slot (F : Tag_Entry_Field) return Natural is (Tag_Entry_Field'Pos (F));
   function Variant_Slot (F : Variant_Field) return Natural is (Variant_Field'Pos (F));
   function Icon_Edit_Slot (F : Icon_Edit_Field) return Natural is (Icon_Edit_Field'Pos (F));
   function Icon_Layer_Slot (F : Icon_Layer_Field) return Natural is (Icon_Layer_Field'Pos (F));
   function Print_Slot (F : Print_Field) return Natural is (Print_Field'Pos (F));
   function Metafile_Slot (F : Metafile_Field) return Natural is (Metafile_Field'Pos (F));
   function Metafile_Record_Slot (F : Metafile_Record_Field) return Natural is (Metafile_Record_Field'Pos (F));
   function Text_Record_Slot (F : Text_Record_Field) return Natural is (Text_Record_Field'Pos (F));
   function C_Heap_Slot (F : C_Heap_Field) return Natural is (C_Heap_Field'Pos (F));
   function Directory_Slot (F : Directory_Field) return Natural is (Directory_Field'Pos (F));
   function Directory_Entry_Slot (F : Directory_Entry_Field) return Natural is (Directory_Entry_Field'Pos (F));

   type Place is record
      Offset : Big;
      Size   : Big;
   end record;

   Max_Places : constant := 32;

   subtype Place_Count is Natural range 0 .. Max_Places;

   type Place_Array is array (Natural range 0 .. Max_Places - 1) of Place;

   type Place_Desc is record
      Count : Place_Count;
      Items : Place_Array;
   end record;

   function Places (T : Table_Id) return Place_Desc;

   function Readable (P : Place) return Boolean is (P.Size in 1 .. Word_Size and then Fits (Max_Row, P.Offset, P.Size));

   function Get (Image : Row_Image; P : Place) return U32 with
     Pre => Readable (P);

   procedure Set (Image : in out Row_Image; P : Place; Value : U32) with
     Pre => Readable (P);

   function Word_At (Offset : Big) return Place is ((Offset, Word_Size));

   function Get_Span (Image : Row_Image; Offset : Big) return Span is
     ((First => Get (Image, Word_At (Offset)), Len => Get (Image, Word_At (Offset + Word_Size))))
   with Pre => Fits (Max_Row, Offset, Span_Size);

   procedure Set_Span (Image : in out Row_Image; Offset : Big; Value : Span) with
     Pre => Fits (Max_Row, Offset, Span_Size);

   function Field_Value (Image : Row_Image; Ps : Place_Desc; Slot : Natural) return U32;

   procedure Set_Field_Value (Image : in out Row_Image; Ps : Place_Desc; Slot : Natural; Value : U32);

   function Field_Span (Image : Row_Image; Ps : Place_Desc; Slot : Natural) return Span;

   procedure Set_Field_Span (Image : in out Row_Image; Ps : Place_Desc; Slot : Natural; Value : Span);

end Lw.Row_Places;
