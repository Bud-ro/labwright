with Interfaces;
with Lw.Rows; use Lw.Rows;

package Lw.Table_Rows with
  Pure
is

   type I16 is new Interfaces.Integer_16;
   type I64 is new Interfaces.Integer_64;
   type F32_Bits is mod 2 ** 32;
   type F64_Bits is mod 2 ** 64;

   type Text_Block_Row is record
      Section     : U32;
      Form        : U32;
      Value       : U32;
      Text        : Span;
      Texts_First : U32;
      Texts_Count : U32;
      Words_First : U32;
      Words_Count : U32;
      Slack       : U32;
      Rest        : Span;
   end record with
     Convention => C;

   for Text_Block_Row use record
      Section     at 0 range 0 .. 31;
      Form        at 4 range 0 .. 31;
      Value       at 8 range 0 .. 31;
      Text        at 12 range 0 .. 63;
      Texts_First at 20 range 0 .. 31;
      Texts_Count at 24 range 0 .. 31;
      Words_First at 28 range 0 .. 31;
      Words_Count at 32 range 0 .. 31;
      Slack       at 36 range 0 .. 31;
      Rest        at 40 range 0 .. 63;
   end record;

   type Text_Block_Row_Array is array (Index range <>) of Text_Block_Row;

   type Number_Block_Row is record
      Section       : U32;
      Form          : U32;
      Value         : U32;
      Words_First   : U32;
      Words_Count   : U32;
      Records_First : U32;
      Records_Count : U32;
      Rest          : Span;
   end record with
     Convention => C;

   for Number_Block_Row use record
      Section       at 0 range 0 .. 31;
      Form          at 4 range 0 .. 31;
      Value         at 8 range 0 .. 31;
      Words_First   at 12 range 0 .. 31;
      Words_Count   at 16 range 0 .. 31;
      Records_First at 20 range 0 .. 31;
      Records_Count at 24 range 0 .. 31;
      Rest          at 28 range 0 .. 63;
   end record;

   type Number_Block_Row_Array is array (Index range <>) of Number_Block_Row;

   type Number_Record_Row is record
      Word   : U32;
      Second : U32;
      Byte   : U32;
   end record with
     Convention => C;

   for Number_Record_Row use record
      Word   at 0 range 0 .. 31;
      Second at 4 range 0 .. 31;
      Byte   at 8 range 0 .. 31;
   end record;

   type Number_Record_Row_Array is array (Index range <>) of Number_Record_Row;

   type Digest_Row is record
      Section : U32;
      Form    : U32;
      Version : U32;
      Digest  : Span;
      Second  : Span;
      Third   : Span;
      Rest    : Span;
   end record with
     Convention => C;

   for Digest_Row use record
      Section at 0 range 0 .. 31;
      Form    at 4 range 0 .. 31;
      Version at 8 range 0 .. 31;
      Digest  at 12 range 0 .. 63;
      Second  at 20 range 0 .. 63;
      Third   at 28 range 0 .. 63;
      Rest    at 36 range 0 .. 63;
   end record;

   type Digest_Row_Array is array (Index range <>) of Digest_Row;

   type Version_Row is record
      Section      : U32;
      Version      : U32;
      Region       : U16;
      Reserved     : U16;
      Version_Text : Span;
      Info_Text    : Span;
      Rest         : Span;
   end record with
     Convention => C;

   for Version_Row use record
      Section      at 0 range 0 .. 31;
      Version      at 4 range 0 .. 31;
      Region       at 8 range 0 .. 15;
      Reserved     at 10 range 0 .. 15;
      Version_Text at 12 range 0 .. 63;
      Info_Text    at 20 range 0 .. 63;
      Rest         at 28 range 0 .. 63;
   end record;

   type Version_Row_Array is array (Index range <>) of Version_Row;

   type Save_Record_Row is record
      Section            : U32;
      Version            : U32;
      Status_Flags       : U32;
      Option_Flags       : U32;
      Flags12            : U32;
      State_Flags        : U32;
      Unknown28          : U32;
      Execution_System   : I32;
      Front_Panel_Grid   : U32;
      Block_Diagram_Grid : U32;
      Unknown16          : U16;
      Window_Flags       : U16;
      Hidden_Buttons     : U16;
      Front_Panel_Flags  : U16;
      Priority           : U16;
      Vi_Type            : U16;
      Region             : U16;
      Control_Style      : U16;
      Unknown40          : U32;
      Unknown44          : U32;
      Unknown48          : U32;
      Unknown52          : Span;
      Unknown80          : Span;
      Digest96           : Span;
      Tail_Form          : U32;
      Unknown112         : U32;
      Unknown116         : U32;
      Unknown136         : U32;
      Unknown140         : U32;
      Unknown120         : Span;
      Digest144          : Span;
      Tail               : Span;
   end record with
     Convention => C;

   for Save_Record_Row use record
      Section            at 0 range 0 .. 31;
      Version            at 4 range 0 .. 31;
      Status_Flags       at 8 range 0 .. 31;
      Option_Flags       at 12 range 0 .. 31;
      Flags12            at 16 range 0 .. 31;
      State_Flags        at 20 range 0 .. 31;
      Unknown28          at 24 range 0 .. 31;
      Execution_System   at 28 range 0 .. 31;
      Front_Panel_Grid   at 32 range 0 .. 31;
      Block_Diagram_Grid at 36 range 0 .. 31;
      Unknown16          at 40 range 0 .. 15;
      Window_Flags       at 42 range 0 .. 15;
      Hidden_Buttons     at 44 range 0 .. 15;
      Front_Panel_Flags  at 46 range 0 .. 15;
      Priority           at 48 range 0 .. 15;
      Vi_Type            at 50 range 0 .. 15;
      Region             at 52 range 0 .. 15;
      Control_Style      at 54 range 0 .. 15;
      Unknown40          at 56 range 0 .. 31;
      Unknown44          at 60 range 0 .. 31;
      Unknown48          at 64 range 0 .. 31;
      Unknown52          at 68 range 0 .. 63;
      Unknown80          at 76 range 0 .. 63;
      Digest96           at 84 range 0 .. 63;
      Tail_Form          at 92 range 0 .. 31;
      Unknown112         at 96 range 0 .. 31;
      Unknown116         at 100 range 0 .. 31;
      Unknown136         at 104 range 0 .. 31;
      Unknown140         at 108 range 0 .. 31;
      Unknown120         at 112 range 0 .. 63;
      Digest144          at 120 range 0 .. 63;
      Tail               at 128 range 0 .. 63;
   end record;

   type Save_Record_Row_Array is array (Index range <>) of Save_Record_Row;

   type History_Row is record
      Section        : U32;
      Format_Version : U32;
      Flags          : U32;
      Revision       : U32;
      Reserved12     : U32;
      Reserved28     : U32;
      Reserved32     : U32;
      Top            : I16;
      Left           : I16;
      Bottom         : I16;
      Right          : I16;
      Unknown16      : U32;
      Unknown36      : U32;
   end record with
     Convention => C;

   for History_Row use record
      Section        at 0 range 0 .. 31;
      Format_Version at 4 range 0 .. 31;
      Flags          at 8 range 0 .. 31;
      Revision       at 12 range 0 .. 31;
      Reserved12     at 16 range 0 .. 31;
      Reserved28     at 20 range 0 .. 31;
      Reserved32     at 24 range 0 .. 31;
      Top            at 28 range 0 .. 15;
      Left           at 30 range 0 .. 15;
      Bottom         at 32 range 0 .. 15;
      Right          at 34 range 0 .. 15;
      Unknown16      at 36 range 0 .. 31;
      Unknown36      at 40 range 0 .. 31;
   end record;

   type History_Row_Array is array (Index range <>) of History_Row;

   type Font_Table_Row is record
      Section          : U32;
      Version          : U16;
      Platform         : U16;
      Predefined_Slots : U16;
      Reserved         : U16;
      Fonts_First      : U32;
      Fonts_Count      : U32;
      Rest             : Span;
   end record with
     Convention => C;

   for Font_Table_Row use record
      Section          at 0 range 0 .. 31;
      Version          at 4 range 0 .. 15;
      Platform         at 6 range 0 .. 15;
      Predefined_Slots at 8 range 0 .. 15;
      Reserved         at 10 range 0 .. 15;
      Fonts_First      at 12 range 0 .. 31;
      Fonts_Count      at 16 range 0 .. 31;
      Rest             at 20 range 0 .. 63;
   end record;

   type Font_Table_Row_Array is array (Index range <>) of Font_Table_Row;

   type Font_Row is record
      Name_Offset   : U32;
      Size          : U16;
      Flags         : U8;
      Style         : U8;
      Weight        : U16;
      Resolved_Size : U16;
      Metric_A      : U16;
      Metric_B      : U16;
      Name          : Span;
   end record with
     Convention => C;

   for Font_Row use record
      Name_Offset   at 0 range 0 .. 31;
      Size          at 4 range 0 .. 15;
      Flags         at 6 range 0 .. 7;
      Style         at 7 range 0 .. 7;
      Weight        at 8 range 0 .. 15;
      Resolved_Size at 10 range 0 .. 15;
      Metric_A      at 12 range 0 .. 15;
      Metric_B      at 14 range 0 .. 15;
      Name          at 16 range 0 .. 63;
   end record;

   type Font_Row_Array is array (Index range <>) of Font_Row;

   type Type_Ref_Row is record
      Section : U32;
      Form    : U32;
      Index   : U32;
      Pool    : U32;
      Rest    : Span;
   end record with
     Convention => C;

   for Type_Ref_Row use record
      Section at 0 range 0 .. 31;
      Form    at 4 range 0 .. 31;
      Index   at 8 range 0 .. 31;
      Pool    at 12 range 0 .. 31;
      Rest    at 16 range 0 .. 63;
   end record;

   type Type_Ref_Row_Array is array (Index range <>) of Type_Ref_Row;

   type Icon_Row is record
      Section : U32;
      Bits    : U32;
      Pixels  : Span;
   end record with
     Convention => C;

   for Icon_Row use record
      Section at 0 range 0 .. 31;
      Bits    at 4 range 0 .. 31;
      Pixels  at 8 range 0 .. 63;
   end record;

   type Icon_Row_Array is array (Index range <>) of Icon_Row;

   type Image_Row is record
      Section     : U32;
      Form        : U32;
      Width       : U16;
      Height      : U16;
      Depth       : U16;
      Unknown16   : U16;
      Pixel_Bytes : I32;
      Picture     : U32;
      Length12    : U32;
      Length18    : U32;
      Unknown40   : U32;
      Unknown44   : U16;
      Unknown46   : U16;
      Head        : Span;
      Pixels      : Span;
      Trailer     : Span;
   end record with
     Convention => C;

   for Image_Row use record
      Section     at 0 range 0 .. 31;
      Form        at 4 range 0 .. 31;
      Width       at 8 range 0 .. 15;
      Height      at 10 range 0 .. 15;
      Depth       at 12 range 0 .. 15;
      Unknown16   at 14 range 0 .. 15;
      Pixel_Bytes at 16 range 0 .. 31;
      Picture     at 20 range 0 .. 31;
      Length12    at 24 range 0 .. 31;
      Length18    at 28 range 0 .. 31;
      Unknown40   at 32 range 0 .. 31;
      Unknown44   at 36 range 0 .. 15;
      Unknown46   at 38 range 0 .. 15;
      Head        at 40 range 0 .. 63;
      Pixels      at 48 range 0 .. 63;
      Trailer     at 56 range 0 .. 63;
   end record;

   type Image_Row_Array is array (Index range <>) of Image_Row;

   type Picture_Row is record
      Section            : U32;
      Form               : U32;
      Width              : U32;
      Height             : U32;
      Ticks_Per_Second   : U32;
      Layer_Count        : U32;
      Frame_Count        : U32;
      Play_Time          : U32;
      Simplicity_Profile : U32;
      Bit_Depth          : U16;
      Colour_Type        : U16;
      Compression        : U16;
      Filter             : U16;
      Interlace          : U16;
      Reserved           : U16;
      Chunks_First       : U32;
      Chunks_Count       : U32;
      Rest               : Span;
   end record with
     Convention => C;

   for Picture_Row use record
      Section            at 0 range 0 .. 31;
      Form               at 4 range 0 .. 31;
      Width              at 8 range 0 .. 31;
      Height             at 12 range 0 .. 31;
      Ticks_Per_Second   at 16 range 0 .. 31;
      Layer_Count        at 20 range 0 .. 31;
      Frame_Count        at 24 range 0 .. 31;
      Play_Time          at 28 range 0 .. 31;
      Simplicity_Profile at 32 range 0 .. 31;
      Bit_Depth          at 36 range 0 .. 15;
      Colour_Type        at 38 range 0 .. 15;
      Compression        at 40 range 0 .. 15;
      Filter             at 42 range 0 .. 15;
      Interlace          at 44 range 0 .. 15;
      Reserved           at 46 range 0 .. 15;
      Chunks_First       at 48 range 0 .. 31;
      Chunks_Count       at 52 range 0 .. 31;
      Rest               at 56 range 0 .. 63;
   end record;

   type Picture_Row_Array is array (Index range <>) of Picture_Row;

   type Picture_Chunk_Row is record
      Type_Of : U32;
      Data    : Span;
   end record with
     Convention => C;

   for Picture_Chunk_Row use record
      Type_Of at 0 range 0 .. 31;
      Data    at 4 range 0 .. 63;
   end record;

   type Picture_Chunk_Row_Array is array (Index range <>) of Picture_Chunk_Row;

   type Code_Row is record
      Section          : U32;
      Form             : U32;
      Architecture     : U32;
      Unknown0         : U32;
      Table_At         : U32;
      Unknown12        : U32;
      Unknown16        : U32;
      Unknown24        : U32;
      Unknown28        : U32;
      Fill             : U32;
      Trailer_Unknown4 : U32;
      Trailer_Fill     : U32;
      Counted          : U32;
      Regions_First    : U32;
      Regions_Count    : U32;
      Imports_First    : U32;
      Imports_Count    : U32;
      Texts_First      : U32;
      Texts_Count      : U32;
      Entries          : Span;
      Pages            : Span;
      Image            : Span;
   end record with
     Convention => C;

   for Code_Row use record
      Section          at 0 range 0 .. 31;
      Form             at 4 range 0 .. 31;
      Architecture     at 8 range 0 .. 31;
      Unknown0         at 12 range 0 .. 31;
      Table_At         at 16 range 0 .. 31;
      Unknown12        at 20 range 0 .. 31;
      Unknown16        at 24 range 0 .. 31;
      Unknown24        at 28 range 0 .. 31;
      Unknown28        at 32 range 0 .. 31;
      Fill             at 36 range 0 .. 31;
      Trailer_Unknown4 at 40 range 0 .. 31;
      Trailer_Fill     at 44 range 0 .. 31;
      Counted          at 48 range 0 .. 31;
      Regions_First    at 52 range 0 .. 31;
      Regions_Count    at 56 range 0 .. 31;
      Imports_First    at 60 range 0 .. 31;
      Imports_Count    at 64 range 0 .. 31;
      Texts_First      at 68 range 0 .. 31;
      Texts_Count      at 72 range 0 .. 31;
      Entries          at 76 range 0 .. 63;
      Pages            at 84 range 0 .. 63;
      Image            at 92 range 0 .. 63;
   end record;

   type Code_Row_Array is array (Index range <>) of Code_Row;

   type Code_Region_Row is record
      Offset       : U32;
      Bytes        : Span;
      Fixups_First : U32;
      Fixups_Count : U32;
   end record with
     Convention => C;

   for Code_Region_Row use record
      Offset       at 0 range 0 .. 31;
      Bytes        at 4 range 0 .. 63;
      Fixups_First at 12 range 0 .. 31;
      Fixups_Count at 16 range 0 .. 31;
   end record;

   type Code_Region_Row_Array is array (Index range <>) of Code_Region_Row;

   type Code_Import_Row is record
      Id           : U16;
      Group        : U16;
      Fixups_First : U32;
      Fixups_Count : U32;
   end record with
     Convention => C;

   for Code_Import_Row use record
      Id           at 0 range 0 .. 15;
      Group        at 2 range 0 .. 15;
      Fixups_First at 4 range 0 .. 31;
      Fixups_Count at 8 range 0 .. 31;
   end record;

   type Code_Import_Row_Array is array (Index range <>) of Code_Import_Row;

   type Code_Fixup_Row is record
      Kind   : U16;
      Region : U16;
      Offset : U32;
      Addend : U32;
   end record with
     Convention => C;

   for Code_Fixup_Row use record
      Kind   at 0 range 0 .. 15;
      Region at 2 range 0 .. 15;
      Offset at 4 range 0 .. 31;
      Addend at 8 range 0 .. 31;
   end record;

   type Code_Fixup_Row_Array is array (Index range <>) of Code_Fixup_Row;

   type Tag_Store_Row is record
      Section       : U32;
      Form          : U32;
      Framing       : U32;
      Objects_First : U32;
      Objects_Count : U32;
      Entries_First : U32;
      Entries_Count : U32;
      Rest          : Span;
   end record with
     Convention => C;

   for Tag_Store_Row use record
      Section       at 0 range 0 .. 31;
      Form          at 4 range 0 .. 31;
      Framing       at 8 range 0 .. 31;
      Objects_First at 12 range 0 .. 31;
      Objects_Count at 16 range 0 .. 31;
      Entries_First at 20 range 0 .. 31;
      Entries_Count at 24 range 0 .. 31;
      Rest          at 28 range 0 .. 63;
   end record;

   type Tag_Store_Row_Array is array (Index range <>) of Tag_Store_Row;

   type Tag_Entry_Row is record
      Name          : Span;
      Variant_First : U32;
      Variant_Count : U32;
      Value         : Span;
   end record with
     Convention => C;

   for Tag_Entry_Row use record
      Name          at 0 range 0 .. 63;
      Variant_First at 8 range 0 .. 31;
      Variant_Count at 12 range 0 .. 31;
      Value         at 16 range 0 .. 63;
   end record;

   type Tag_Entry_Row_Array is array (Index range <>) of Tag_Entry_Row;

   type Variant_Row is record
      Section          : U32;
      Version          : U32;
      Pool_First       : U32;
      Pool_Count       : U32;
      Name             : Span;
      Data             : Span;
      Classed          : Span;
      Edits_First      : U32;
      Edits_Count      : U32;
      Attributes_First : U32;
      Attributes_Count : U32;
   end record with
     Convention => C;

   for Variant_Row use record
      Section          at 0 range 0 .. 31;
      Version          at 4 range 0 .. 31;
      Pool_First       at 8 range 0 .. 31;
      Pool_Count       at 12 range 0 .. 31;
      Name             at 16 range 0 .. 63;
      Data             at 24 range 0 .. 63;
      Classed          at 32 range 0 .. 63;
      Edits_First      at 40 range 0 .. 31;
      Edits_Count      at 44 range 0 .. 31;
      Attributes_First at 48 range 0 .. 31;
      Attributes_Count at 52 range 0 .. 31;
   end record;

   type Variant_Row_Array is array (Index range <>) of Variant_Row;

   type Icon_Edit_Row is record
      Version      : Span;
      Class_First  : U32;
      Class_Count  : U32;
      Class_Major  : U16;
      Class_Minor  : U16;
      Class_Fix    : U16;
      Class_Build  : U16;
      Unknown0     : U16;
      Unknown2     : U16;
      Path_Type    : U32;
      Path_First   : U32;
      Path_Count   : U32;
      Composite    : Span;
      Layers_First : U32;
      Layers_Count : U32;
      Texts_First  : U32;
      Texts_Count  : U32;
      Words_First  : U32;
      Words_Count  : U32;
      Font         : Span;
      Bytes_First  : U32;
      Bytes_Count  : U32;
   end record with
     Convention => C;

   for Icon_Edit_Row use record
      Version      at 0 range 0 .. 63;
      Class_First  at 8 range 0 .. 31;
      Class_Count  at 12 range 0 .. 31;
      Class_Major  at 16 range 0 .. 15;
      Class_Minor  at 18 range 0 .. 15;
      Class_Fix    at 20 range 0 .. 15;
      Class_Build  at 22 range 0 .. 15;
      Unknown0     at 24 range 0 .. 15;
      Unknown2     at 26 range 0 .. 15;
      Path_Type    at 28 range 0 .. 31;
      Path_First   at 32 range 0 .. 31;
      Path_Count   at 36 range 0 .. 31;
      Composite    at 40 range 0 .. 63;
      Layers_First at 48 range 0 .. 31;
      Layers_Count at 52 range 0 .. 31;
      Texts_First  at 56 range 0 .. 31;
      Texts_Count  at 60 range 0 .. 31;
      Words_First  at 64 range 0 .. 31;
      Words_Count  at 68 range 0 .. 31;
      Font         at 72 range 0 .. 63;
      Bytes_First  at 80 range 0 .. 31;
      Bytes_Count  at 84 range 0 .. 31;
   end record;

   type Icon_Edit_Row_Array is array (Index range <>) of Icon_Edit_Row;

   type Icon_Layer_Row is record
      Class_First  : U32;
      Class_Count  : U32;
      Class_Major  : U16;
      Class_Minor  : U16;
      Class_Fix    : U16;
      Class_Build  : U16;
      Unknown0     : I32;
      Unknown4     : I32;
      Name         : Span;
      Unknown_End0 : U8;
      Unknown_End1 : U8;
      Unknown_End2 : U16;
      Form         : U32;
      Top          : I16;
      Left         : I16;
      Bottom       : I16;
      Right        : I16;
      Depth        : U16;
      Unknown28    : U16;
      Unknown20    : U32;
      Unknown24    : U32;
      Pixels       : Span;
      Mask         : Span;
      Picture      : Span;
   end record with
     Convention => C;

   for Icon_Layer_Row use record
      Class_First  at 0 range 0 .. 31;
      Class_Count  at 4 range 0 .. 31;
      Class_Major  at 8 range 0 .. 15;
      Class_Minor  at 10 range 0 .. 15;
      Class_Fix    at 12 range 0 .. 15;
      Class_Build  at 14 range 0 .. 15;
      Unknown0     at 16 range 0 .. 31;
      Unknown4     at 20 range 0 .. 31;
      Name         at 24 range 0 .. 63;
      Unknown_End0 at 32 range 0 .. 7;
      Unknown_End1 at 33 range 0 .. 7;
      Unknown_End2 at 34 range 0 .. 15;
      Form         at 36 range 0 .. 31;
      Top          at 40 range 0 .. 15;
      Left         at 42 range 0 .. 15;
      Bottom       at 44 range 0 .. 15;
      Right        at 46 range 0 .. 15;
      Depth        at 48 range 0 .. 15;
      Unknown28    at 50 range 0 .. 15;
      Unknown20    at 52 range 0 .. 31;
      Unknown24    at 56 range 0 .. 31;
      Pixels       at 60 range 0 .. 63;
      Mask         at 68 range 0 .. 63;
      Picture      at 76 range 0 .. 63;
   end record;

   type Icon_Layer_Row_Array is array (Index range <>) of Icon_Layer_Row;

   type Print_Row is record
      Section                       : U32;
      Zero0                         : U32;
      Unknown4                      : U32;
      Zero16                        : U32;
      Zero24                        : U32;
      Pixels_Per_Point              : F32_Bits;
      Margin_Top                    : F32_Bits;
      Margin_Left                   : F32_Bits;
      Margin_Bottom                 : F32_Bits;
      Margin_Right                  : F32_Bits;
      Half116                       : F32_Bits;
      Printable_Height_Pixels       : U16;
      Printable_Width_Pixels        : U16;
      Printable_Height_Points       : U16;
      Printable_Width_Points        : U16;
      Printable_Height_Points_Again : U16;
      Printable_Width_Points_Again  : U16;
      Unknown8                      : U32;
      Unknown12                     : U32;
      Unknown36                     : U32;
      Unknown40                     : U32;
      Unknown44                     : U32;
      Unknown76                     : U32;
      Unknown80                     : U32;
      Unknown84                     : U32;
      Unknown88                     : U32;
      Unknown108                    : U32;
      Extra_First                   : U32;
      Extra_Count                   : U32;
   end record with
     Convention => C;

   for Print_Row use record
      Section                       at 0 range 0 .. 31;
      Zero0                         at 4 range 0 .. 31;
      Unknown4                      at 8 range 0 .. 31;
      Zero16                        at 12 range 0 .. 31;
      Zero24                        at 16 range 0 .. 31;
      Pixels_Per_Point              at 20 range 0 .. 31;
      Margin_Top                    at 24 range 0 .. 31;
      Margin_Left                   at 28 range 0 .. 31;
      Margin_Bottom                 at 32 range 0 .. 31;
      Margin_Right                  at 36 range 0 .. 31;
      Half116                       at 40 range 0 .. 31;
      Printable_Height_Pixels       at 44 range 0 .. 15;
      Printable_Width_Pixels        at 46 range 0 .. 15;
      Printable_Height_Points       at 48 range 0 .. 15;
      Printable_Width_Points        at 50 range 0 .. 15;
      Printable_Height_Points_Again at 52 range 0 .. 15;
      Printable_Width_Points_Again  at 54 range 0 .. 15;
      Unknown8                      at 56 range 0 .. 31;
      Unknown12                     at 60 range 0 .. 31;
      Unknown36                     at 64 range 0 .. 31;
      Unknown40                     at 68 range 0 .. 31;
      Unknown44                     at 72 range 0 .. 31;
      Unknown76                     at 76 range 0 .. 31;
      Unknown80                     at 80 range 0 .. 31;
      Unknown84                     at 84 range 0 .. 31;
      Unknown88                     at 88 range 0 .. 31;
      Unknown108                    at 92 range 0 .. 31;
      Extra_First                   at 96 range 0 .. 31;
      Extra_Count                   at 100 range 0 .. 31;
   end record;

   type Print_Row_Array is array (Index range <>) of Print_Row;

   type Metafile_Row is record
      Section            : U32;
      Bounds_Left        : I32;
      Bounds_Top         : I32;
      Bounds_Right       : I32;
      Bounds_Bottom      : I32;
      Frame_Left         : I32;
      Frame_Top          : I32;
      Frame_Right        : I32;
      Frame_Bottom       : I32;
      Version            : U32;
      File_Bytes         : U32;
      Record_Count       : U32;
      Handle_Count       : U16;
      Reserved           : U16;
      Description_Length : U32;
      Description_Offset : U32;
      Palette_Entries    : U32;
      Device_Width       : U32;
      Device_Height      : U32;
      Device_Width_Mm    : U32;
      Device_Height_Mm   : U32;
      Header_Rest        : Span;
      Records_First      : U32;
      Records_Count      : U32;
      Rest               : Span;
   end record with
     Convention => C;

   for Metafile_Row use record
      Section            at 0 range 0 .. 31;
      Bounds_Left        at 4 range 0 .. 31;
      Bounds_Top         at 8 range 0 .. 31;
      Bounds_Right       at 12 range 0 .. 31;
      Bounds_Bottom      at 16 range 0 .. 31;
      Frame_Left         at 20 range 0 .. 31;
      Frame_Top          at 24 range 0 .. 31;
      Frame_Right        at 28 range 0 .. 31;
      Frame_Bottom       at 32 range 0 .. 31;
      Version            at 36 range 0 .. 31;
      File_Bytes         at 40 range 0 .. 31;
      Record_Count       at 44 range 0 .. 31;
      Handle_Count       at 48 range 0 .. 15;
      Reserved           at 50 range 0 .. 15;
      Description_Length at 52 range 0 .. 31;
      Description_Offset at 56 range 0 .. 31;
      Palette_Entries    at 60 range 0 .. 31;
      Device_Width       at 64 range 0 .. 31;
      Device_Height      at 68 range 0 .. 31;
      Device_Width_Mm    at 72 range 0 .. 31;
      Device_Height_Mm   at 76 range 0 .. 31;
      Header_Rest        at 80 range 0 .. 63;
      Records_First      at 88 range 0 .. 31;
      Records_Count      at 92 range 0 .. 31;
      Rest               at 96 range 0 .. 63;
   end record;

   type Metafile_Row_Array is array (Index range <>) of Metafile_Row;

   type Metafile_Record_Row is record
      Type_Of     : U32;
      Parameters  : Span;
      Words_First : U32;
      Words_Count : U32;
      Bitmap_Info : Span;
      Bits        : Span;
   end record with
     Convention => C;

   for Metafile_Record_Row use record
      Type_Of     at 0 range 0 .. 31;
      Parameters  at 4 range 0 .. 63;
      Words_First at 12 range 0 .. 31;
      Words_Count at 16 range 0 .. 31;
      Bitmap_Info at 20 range 0 .. 63;
      Bits        at 28 range 0 .. 63;
   end record;

   type Metafile_Record_Row_Array is array (Index range <>) of Metafile_Record_Row;

   type Text_Record_Row is record
      Section    : U32;
      Unknown8   : U32;
      Background : U32;
      Zero36     : U32;
      Top        : I16;
      Left       : I16;
      Bottom     : I16;
      Right      : I16;
      Unknown0   : U32;
      Unknown4   : U32;
      Unknown20  : U32;
      Unknown24  : U32;
      Unknown28  : U32;
      Unknown32  : U32;
      Unknown44  : U32;
      Unknown48  : U32;
      Unknown52  : U32;
      Unknown56  : U32;
      Unknown60  : U32;
      Unknown64  : U32;
      Unknown68  : U32;
      Runs_First : U32;
      Runs_Count : U32;
   end record with
     Convention => C;

   for Text_Record_Row use record
      Section    at 0 range 0 .. 31;
      Unknown8   at 4 range 0 .. 31;
      Background at 8 range 0 .. 31;
      Zero36     at 12 range 0 .. 31;
      Top        at 16 range 0 .. 15;
      Left       at 18 range 0 .. 15;
      Bottom     at 20 range 0 .. 15;
      Right      at 22 range 0 .. 15;
      Unknown0   at 24 range 0 .. 31;
      Unknown4   at 28 range 0 .. 31;
      Unknown20  at 32 range 0 .. 31;
      Unknown24  at 36 range 0 .. 31;
      Unknown28  at 40 range 0 .. 31;
      Unknown32  at 44 range 0 .. 31;
      Unknown44  at 48 range 0 .. 31;
      Unknown48  at 52 range 0 .. 31;
      Unknown52  at 56 range 0 .. 31;
      Unknown56  at 60 range 0 .. 31;
      Unknown60  at 64 range 0 .. 31;
      Unknown64  at 68 range 0 .. 31;
      Unknown68  at 72 range 0 .. 31;
      Runs_First at 76 range 0 .. 31;
      Runs_Count at 80 range 0 .. 31;
   end record;

   type Text_Record_Row_Array is array (Index range <>) of Text_Record_Row;

   type Object_Row is record
      Oid             : U32;
      Record_Of       : U32;
      Parent          : U32;
      End_Of          : U32;
      Class_Code      : U16;
      Heap            : U8;
      Role            : U8;
      Flags           : U32;
      Left            : I32;
      Top             : I32;
      Right           : I32;
      Bottom          : I32;
      Has_Bounds      : U16;
      Depth           : U16;
      Carries         : U8;
      Carries_Basis   : U8;
      Holds_Terminals : U16;
      Label           : Span;
      Short_Text      : U32;
      Type_Of         : U32;
      Background      : U32;
      Foreground      : U32;
      Content         : U32;
      Chrome          : U32;
   end record with
     Convention => C;

   for Object_Row use record
      Oid             at 0 range 0 .. 31;
      Record_Of       at 4 range 0 .. 31;
      Parent          at 8 range 0 .. 31;
      End_Of          at 12 range 0 .. 31;
      Class_Code      at 16 range 0 .. 15;
      Heap            at 18 range 0 .. 7;
      Role            at 19 range 0 .. 7;
      Flags           at 20 range 0 .. 31;
      Left            at 24 range 0 .. 31;
      Top             at 28 range 0 .. 31;
      Right           at 32 range 0 .. 31;
      Bottom          at 36 range 0 .. 31;
      Has_Bounds      at 40 range 0 .. 15;
      Depth           at 42 range 0 .. 15;
      Carries         at 44 range 0 .. 7;
      Carries_Basis   at 45 range 0 .. 7;
      Holds_Terminals at 46 range 0 .. 15;
      Label           at 48 range 0 .. 63;
      Short_Text      at 56 range 0 .. 31;
      Type_Of         at 60 range 0 .. 31;
      Background      at 64 range 0 .. 31;
      Foreground      at 68 range 0 .. 31;
      Content         at 72 range 0 .. 31;
      Chrome          at 76 range 0 .. 31;
   end record;

   type Object_Row_Array is array (Index range <>) of Object_Row;

   type Reference_Row is record
      Owner      : U32;
      Record_Of  : U32;
      Target_Oid : U32;
      Target     : U32;
      Kind       : U32;
   end record with
     Convention => C;

   for Reference_Row use record
      Owner      at 0 range 0 .. 31;
      Record_Of  at 4 range 0 .. 31;
      Target_Oid at 8 range 0 .. 31;
      Target     at 12 range 0 .. 31;
      Kind       at 16 range 0 .. 31;
   end record;

   type Reference_Row_Array is array (Index range <>) of Reference_Row;

   type Node_Row is record
      Object           : U32;
      Kind             : U32;
      What             : U32;
      Variant          : U32;
      Frame            : U32;
      Inside           : U32;
      Terminals_First  : U32;
      Terminals_Count  : U32;
      Candidates       : U32;
      Text             : Span;
      Path             : Span;
      Path_Base        : U32;
      Path_Parts_First : U32;
      Path_Parts_Count : U32;
   end record with
     Convention => C;

   for Node_Row use record
      Object           at 0 range 0 .. 31;
      Kind             at 4 range 0 .. 31;
      What             at 8 range 0 .. 31;
      Variant          at 12 range 0 .. 31;
      Frame            at 16 range 0 .. 31;
      Inside           at 20 range 0 .. 31;
      Terminals_First  at 24 range 0 .. 31;
      Terminals_Count  at 28 range 0 .. 31;
      Candidates       at 32 range 0 .. 31;
      Text             at 36 range 0 .. 63;
      Path             at 44 range 0 .. 63;
      Path_Base        at 52 range 0 .. 31;
      Path_Parts_First at 56 range 0 .. 31;
      Path_Parts_Count at 60 range 0 .. 31;
   end record;

   type Node_Row_Array is array (Index range <>) of Node_Row;

   type Terminal_Row is record
      Object     : U32;
      Node       : U32;
      Index      : U32;
      Wire       : U32;
      Stands_For : U32;
      Type_Of    : U32;
      Direction  : U8;
      Role       : U8;
      Flags      : U8;
      Reserved   : U8;
      Pair       : U32;
      Frame      : U32;
      Border     : U32;
      Part_Flags : U32;
      Glyph      : U32;
      Name       : Span;
      Attach_X   : I32;
      Attach_Y   : I32;
      Left       : I32;
      Top        : I32;
      Right      : I32;
      Bottom     : I32;
   end record with
     Convention => C;

   for Terminal_Row use record
      Object     at 0 range 0 .. 31;
      Node       at 4 range 0 .. 31;
      Index      at 8 range 0 .. 31;
      Wire       at 12 range 0 .. 31;
      Stands_For at 16 range 0 .. 31;
      Type_Of    at 20 range 0 .. 31;
      Direction  at 24 range 0 .. 7;
      Role       at 25 range 0 .. 7;
      Flags      at 26 range 0 .. 7;
      Reserved   at 27 range 0 .. 7;
      Pair       at 28 range 0 .. 31;
      Frame      at 32 range 0 .. 31;
      Border     at 36 range 0 .. 31;
      Part_Flags at 40 range 0 .. 31;
      Glyph      at 44 range 0 .. 31;
      Name       at 48 range 0 .. 63;
      Attach_X   at 56 range 0 .. 31;
      Attach_Y   at 60 range 0 .. 31;
      Left       at 64 range 0 .. 31;
      Top        at 68 range 0 .. 31;
      Right      at 72 range 0 .. 31;
      Bottom     at 76 range 0 .. 31;
   end record;

   type Terminal_Row_Array is array (Index range <>) of Terminal_Row;

   type Wire_Row is record
      Object         : U32;
      Type_Code      : U8;
      Dimensions     : U8;
      Fidelity       : U8;
      Known          : U8;
      Depth          : U8;
      Reserved0      : U8;
      Reserved1      : U8;
      Reserved2      : U8;
      Type_Of        : U32;
      Frame          : U32;
      Inside         : U32;
      Net            : U32;
      Net_Type       : U32;
      Net_Carries    : U8;
      Net_Reserved0  : U8;
      Net_Reserved1  : U8;
      Net_Reserved2  : U8;
      Net_Flags      : U32;
      Source         : U32;
      Ends_First     : U32;
      Ends_Count     : U32;
      Segments_First : U32;
      Segments_Count : U32;
   end record with
     Convention => C;

   for Wire_Row use record
      Object         at 0 range 0 .. 31;
      Type_Code      at 4 range 0 .. 7;
      Dimensions     at 5 range 0 .. 7;
      Fidelity       at 6 range 0 .. 7;
      Known          at 7 range 0 .. 7;
      Depth          at 8 range 0 .. 7;
      Reserved0      at 9 range 0 .. 7;
      Reserved1      at 10 range 0 .. 7;
      Reserved2      at 11 range 0 .. 7;
      Type_Of        at 12 range 0 .. 31;
      Frame          at 16 range 0 .. 31;
      Inside         at 20 range 0 .. 31;
      Net            at 24 range 0 .. 31;
      Net_Type       at 28 range 0 .. 31;
      Net_Carries    at 32 range 0 .. 7;
      Net_Reserved0  at 33 range 0 .. 7;
      Net_Reserved1  at 34 range 0 .. 7;
      Net_Reserved2  at 35 range 0 .. 7;
      Net_Flags      at 36 range 0 .. 31;
      Source         at 40 range 0 .. 31;
      Ends_First     at 44 range 0 .. 31;
      Ends_Count     at 48 range 0 .. 31;
      Segments_First at 52 range 0 .. 31;
      Segments_Count at 56 range 0 .. 31;
   end record;

   type Wire_Row_Array is array (Index range <>) of Wire_Row;

   type Wire_End_Row is record
      Wire          : U32;
      Terminal      : U32;
      Object        : U32;
      Oid           : U32;
      Type_Of       : U32;
      Has           : U32;
      Anchor_Left   : I32;
      Anchor_Top    : I32;
      Anchor_Right  : I32;
      Anchor_Bottom : I32;
      Meets_Left    : I32;
      Meets_Top     : I32;
      Meets_Right   : I32;
      Meets_Bottom  : I32;
      Segment       : U32;
      Segment_Point : U32;
      Placed        : U32;
      Heading_X     : I32;
      Heading_Y     : I32;
   end record with
     Convention => C;

   for Wire_End_Row use record
      Wire          at 0 range 0 .. 31;
      Terminal      at 4 range 0 .. 31;
      Object        at 8 range 0 .. 31;
      Oid           at 12 range 0 .. 31;
      Type_Of       at 16 range 0 .. 31;
      Has           at 20 range 0 .. 31;
      Anchor_Left   at 24 range 0 .. 31;
      Anchor_Top    at 28 range 0 .. 31;
      Anchor_Right  at 32 range 0 .. 31;
      Anchor_Bottom at 36 range 0 .. 31;
      Meets_Left    at 40 range 0 .. 31;
      Meets_Top     at 44 range 0 .. 31;
      Meets_Right   at 48 range 0 .. 31;
      Meets_Bottom  at 52 range 0 .. 31;
      Segment       at 56 range 0 .. 31;
      Segment_Point at 60 range 0 .. 31;
      Placed        at 64 range 0 .. 31;
      Heading_X     at 68 range 0 .. 31;
      Heading_Y     at 72 range 0 .. 31;
   end record;

   type Wire_End_Row_Array is array (Index range <>) of Wire_End_Row;

   type Wire_Segment_Row is record
      From_X        : I32;
      From_Y        : I32;
      To_X          : I32;
      To_Y          : I32;
      From_Junction : U16;
      To_Junction   : U16;
   end record with
     Convention => C;

   for Wire_Segment_Row use record
      From_X        at 0 range 0 .. 31;
      From_Y        at 4 range 0 .. 31;
      To_X          at 8 range 0 .. 31;
      To_Y          at 12 range 0 .. 31;
      From_Junction at 16 range 0 .. 15;
      To_Junction   at 18 range 0 .. 15;
   end record;

   type Wire_Segment_Row_Array is array (Index range <>) of Wire_Segment_Row;

   type Structure_Row is record
      Object        : U32;
      Kind          : U32;
      Frames_First  : U32;
      Frames_Count  : U32;
      Shown         : U32;
      Default_Frame : U32;
      Label         : Span;
      Label_Short   : U32;
   end record with
     Convention => C;

   for Structure_Row use record
      Object        at 0 range 0 .. 31;
      Kind          at 4 range 0 .. 31;
      Frames_First  at 8 range 0 .. 31;
      Frames_Count  at 12 range 0 .. 31;
      Shown         at 16 range 0 .. 31;
      Default_Frame at 20 range 0 .. 31;
      Label         at 24 range 0 .. 63;
      Label_Short   at 32 range 0 .. 31;
   end record;

   type Structure_Row_Array is array (Index range <>) of Structure_Row;

   type Frame_Row is record
      Object       : U32;
      Structure    : U32;
      Index        : U32;
      Ranges_First : U32;
      Ranges_Count : U32;
      Flags        : U32;
   end record with
     Convention => C;

   for Frame_Row use record
      Object       at 0 range 0 .. 31;
      Structure    at 4 range 0 .. 31;
      Index        at 8 range 0 .. 31;
      Ranges_First at 12 range 0 .. 31;
      Ranges_Count at 16 range 0 .. 31;
      Flags        at 20 range 0 .. 31;
   end record;

   type Frame_Row_Array is array (Index range <>) of Frame_Row;

   type Case_Range_Row is record
      Low        : I32;
      High       : I32;
      Low_Bound  : U8;
      High_Bound : U8;
      Text_Form  : U16;
      Text       : Span;
      High_Text  : Span;
      Order      : U32;
   end record with
     Convention => C;

   for Case_Range_Row use record
      Low        at 0 range 0 .. 31;
      High       at 4 range 0 .. 31;
      Low_Bound  at 8 range 0 .. 7;
      High_Bound at 9 range 0 .. 7;
      Text_Form  at 10 range 0 .. 15;
      Text       at 12 range 0 .. 63;
      High_Text  at 20 range 0 .. 63;
      Order      at 28 range 0 .. 31;
   end record;

   type Case_Range_Row_Array is array (Index range <>) of Case_Range_Row;

   type Constant_Row is record
      Object         : U32;
      Type_Of        : U32;
      Kind           : U8;
      By_Type        : U8;
      Reserved       : U16;
      First_Shown    : U32;
      Integer        : I64;
      Number         : F64_Bits;
      Text           : Span;
      Raw            : Span;
      Label          : Span;
      Label_Short    : U32;
      Format         : U32;
      Elements_First : U32;
      Elements_Count : U32;
      Dims_First     : U32;
      Dims_Count     : U32;
      Parts_First    : U32;
      Parts_Count    : U32;
      Path_Base      : U32;
      Reserved2      : U32;
      Fraction       : U64;
   end record with
     Convention => C;

   for Constant_Row use record
      Object         at 0 range 0 .. 31;
      Type_Of        at 4 range 0 .. 31;
      Kind           at 8 range 0 .. 7;
      By_Type        at 9 range 0 .. 7;
      Reserved       at 10 range 0 .. 15;
      First_Shown    at 12 range 0 .. 31;
      Integer        at 16 range 0 .. 63;
      Number         at 24 range 0 .. 63;
      Text           at 32 range 0 .. 63;
      Raw            at 40 range 0 .. 63;
      Label          at 48 range 0 .. 63;
      Label_Short    at 56 range 0 .. 31;
      Format         at 60 range 0 .. 31;
      Elements_First at 64 range 0 .. 31;
      Elements_Count at 68 range 0 .. 31;
      Dims_First     at 72 range 0 .. 31;
      Dims_Count     at 76 range 0 .. 31;
      Parts_First    at 80 range 0 .. 31;
      Parts_Count    at 84 range 0 .. 31;
      Path_Base      at 88 range 0 .. 31;
      Reserved2      at 92 range 0 .. 31;
      Fraction       at 96 range 0 .. 63;
   end record;

   type Constant_Row_Array is array (Index range <>) of Constant_Row;

   type Control_Row is record
      Object           : U32;
      Display          : U32;
      Type_Of          : U32;
      Pane_Terminal    : U32;
      Indicator        : U8;
      Range_Of         : U8;
      Reserved         : U16;
      Items_First      : U32;
      Items_Count      : U32;
      Diagram_Terminal : U32;
      Minimum          : F64_Bits;
      Maximum          : F64_Bits;
   end record with
     Convention => C;

   for Control_Row use record
      Object           at 0 range 0 .. 31;
      Display          at 4 range 0 .. 31;
      Type_Of          at 8 range 0 .. 31;
      Pane_Terminal    at 12 range 0 .. 31;
      Indicator        at 16 range 0 .. 7;
      Range_Of         at 17 range 0 .. 7;
      Reserved         at 18 range 0 .. 15;
      Items_First      at 20 range 0 .. 31;
      Items_Count      at 24 range 0 .. 31;
      Diagram_Terminal at 28 range 0 .. 31;
      Minimum          at 32 range 0 .. 63;
      Maximum          at 40 range 0 .. 63;
   end record;

   type Control_Row_Array is array (Index range <>) of Control_Row;

   type Draw_Row is record
      Object        : U32;
      Flags         : U32;
      Part          : U32;
      Left          : I32;
      Top           : I32;
      Right         : I32;
      Bottom        : I32;
      Wire          : U32;
      Glyph         : U32;
      Target        : U32;
      Target_Left   : I32;
      Target_Top    : I32;
      Target_Right  : I32;
      Target_Bottom : I32;
   end record with
     Convention => C;

   for Draw_Row use record
      Object        at 0 range 0 .. 31;
      Flags         at 4 range 0 .. 31;
      Part          at 8 range 0 .. 31;
      Left          at 12 range 0 .. 31;
      Top           at 16 range 0 .. 31;
      Right         at 20 range 0 .. 31;
      Bottom        at 24 range 0 .. 31;
      Wire          at 28 range 0 .. 31;
      Glyph         at 32 range 0 .. 31;
      Target        at 36 range 0 .. 31;
      Target_Left   at 40 range 0 .. 31;
      Target_Top    at 44 range 0 .. 31;
      Target_Right  at 48 range 0 .. 31;
      Target_Bottom at 52 range 0 .. 31;
   end record;

   type Draw_Row_Array is array (Index range <>) of Draw_Row;

   type Dependency_Name_Row is record
      Link        : U32;
      Texts_First : U32;
      Texts_Count : U32;
   end record with
     Convention => C;

   for Dependency_Name_Row use record
      Link        at 0 range 0 .. 31;
      Texts_First at 4 range 0 .. 31;
      Texts_Count at 8 range 0 .. 31;
   end record;

   type Dependency_Name_Row_Array is array (Index range <>) of Dependency_Name_Row;

   type Link_Path_Row is record
      Link        : U32;
      Part        : U32;
      Base        : U32;
      Parts_First : U32;
      Parts_Count : U32;
      In_Vi_Lib   : U32;
   end record with
     Convention => C;

   for Link_Path_Row use record
      Link        at 0 range 0 .. 31;
      Part        at 4 range 0 .. 31;
      Base        at 8 range 0 .. 31;
      Parts_First at 12 range 0 .. 31;
      Parts_Count at 16 range 0 .. 31;
      In_Vi_Lib   at 20 range 0 .. 31;
   end record;

   type Link_Path_Row_Array is array (Index range <>) of Link_Path_Row;

   type Type_View_Row is record
      Resolved      : U32;
      Element       : U32;
      Members_First : U32;
      Members_Count : U32;
      Flags         : U32;
   end record with
     Convention => C;

   for Type_View_Row use record
      Resolved      at 0 range 0 .. 31;
      Element       at 4 range 0 .. 31;
      Members_First at 8 range 0 .. 31;
      Members_Count at 12 range 0 .. 31;
      Flags         at 16 range 0 .. 31;
   end record;

   type Type_View_Row_Array is array (Index range <>) of Type_View_Row;

   type Type_Member_Row is record
      Type_Of : U32;
   end record with
     Convention => C;

   for Type_Member_Row use record
      Type_Of at 0 range 0 .. 31;
   end record;

   type Type_Member_Row_Array is array (Index range <>) of Type_Member_Row;

   type Pane_Slot_Row is record
      Type_Of : U32;
      Control : U32;
   end record with
     Convention => C;

   for Pane_Slot_Row use record
      Type_Of at 0 range 0 .. 31;
      Control at 4 range 0 .. 31;
   end record;

   type Pane_Slot_Row_Array is array (Index range <>) of Pane_Slot_Row;

   type Summary_Row is record
      Name                : Span;
      Title               : Span;
      Version             : U32;
      Major               : U16;
      Minor               : U8;
      Patch               : U8;
      Libraries_First     : U32;
      Libraries_Count     : U32;
      Diagram             : U32;
      Panel               : U32;
      Text_Encoding       : U32;
      Text_Encoding_Basis : U32;
   end record with
     Convention => C;

   for Summary_Row use record
      Name                at 0 range 0 .. 63;
      Title               at 8 range 0 .. 63;
      Version             at 16 range 0 .. 31;
      Major               at 20 range 0 .. 15;
      Minor               at 22 range 0 .. 7;
      Patch               at 23 range 0 .. 7;
      Libraries_First     at 24 range 0 .. 31;
      Libraries_Count     at 28 range 0 .. 31;
      Diagram             at 32 range 0 .. 31;
      Panel               at 36 range 0 .. 31;
      Text_Encoding       at 40 range 0 .. 31;
      Text_Encoding_Basis at 44 range 0 .. 31;
   end record;

   type Summary_Row_Array is array (Index range <>) of Summary_Row;

   type Utf8_Text_Row is record
      Source : Span;
      Utf8   : Span;
   end record with
     Convention => C;

   for Utf8_Text_Row use record
      Source at 0 range 0 .. 63;
      Utf8   at 8 range 0 .. 63;
   end record;

   type Utf8_Text_Row_Array is array (Index range <>) of Utf8_Text_Row;

   type Coverage_Row is record
      Section   : U32;
      Bytes     : U32;
      Undecoded : U32;
      Classed   : U32;
   end record with
     Convention => C;

   for Coverage_Row use record
      Section   at 0 range 0 .. 31;
      Bytes     at 4 range 0 .. 31;
      Undecoded at 8 range 0 .. 31;
      Classed   at 12 range 0 .. 31;
   end record;

   type Coverage_Row_Array is array (Index range <>) of Coverage_Row;

   type Object_Text_Row is record
      Object : U32;
      Kind   : U32;
      Text   : Span;
   end record with
     Convention => C;

   for Object_Text_Row use record
      Object at 0 range 0 .. 31;
      Kind   at 4 range 0 .. 31;
      Text   at 8 range 0 .. 63;
   end record;

   type Object_Text_Row_Array is array (Index range <>) of Object_Text_Row;

   type Label_Row is record
      Object     : U32;
      Owner      : U32;
      Flags      : U32;
      Font       : U32;
      Runs_First : U32;
      Runs_Count : U32;
   end record with
     Convention => C;

   for Label_Row use record
      Object     at 0 range 0 .. 31;
      Owner      at 4 range 0 .. 31;
      Flags      at 8 range 0 .. 31;
      Font       at 12 range 0 .. 31;
      Runs_First at 16 range 0 .. 31;
      Runs_Count at 20 range 0 .. 31;
   end record;

   type Label_Row_Array is array (Index range <>) of Label_Row;

   type Text_Run_Row is record
      Start : U32;
      Font  : U32;
   end record with
     Convention => C;

   for Text_Run_Row use record
      Start at 0 range 0 .. 31;
      Font  at 4 range 0 .. 31;
   end record;

   type Text_Run_Row_Array is array (Index range <>) of Text_Run_Row;

   type Tag_Row is record
      Tag        : U32;
      Body_Table : U16;
      Reserved   : U16;
      Name       : Span;
      Doc        : Span;
   end record with
     Convention => C;

   for Tag_Row use record
      Tag        at 0 range 0 .. 31;
      Body_Table at 4 range 0 .. 15;
      Reserved   at 6 range 0 .. 15;
      Name       at 8 range 0 .. 63;
      Doc        at 16 range 0 .. 63;
   end record;

   type Tag_Row_Array is array (Index range <>) of Tag_Row;

   type Class_Row is record
      Code     : U16;
      Heap     : U16;
      Role     : U16;
      Standing : U16;
      Name     : Span;
      Key      : Span;
   end record with
     Convention => C;

   for Class_Row use record
      Code     at 0 range 0 .. 15;
      Heap     at 2 range 0 .. 15;
      Role     at 4 range 0 .. 15;
      Standing at 6 range 0 .. 15;
      Name     at 8 range 0 .. 63;
      Key      at 16 range 0 .. 63;
   end record;

   type Class_Row_Array is array (Index range <>) of Class_Row;

   type Attribute_Row is record
      Id       : U16;
      Space    : U16;
      Value    : U16;
      Standing : U16;
      Name     : Span;
   end record with
     Convention => C;

   for Attribute_Row use record
      Id       at 0 range 0 .. 15;
      Space    at 2 range 0 .. 15;
      Value    at 4 range 0 .. 15;
      Standing at 6 range 0 .. 15;
      Name     at 8 range 0 .. 63;
   end record;

   type Attribute_Row_Array is array (Index range <>) of Attribute_Row;

   type Type_Code_Row is record
      Code     : U8;
      Shape    : U8;
      Standing : U16;
      Family   : U32;
      Name     : Span;
   end record with
     Convention => C;

   for Type_Code_Row use record
      Code     at 0 range 0 .. 7;
      Shape    at 1 range 0 .. 7;
      Standing at 2 range 0 .. 15;
      Family   at 4 range 0 .. 31;
      Name     at 8 range 0 .. 63;
   end record;

   type Type_Code_Row_Array is array (Index range <>) of Type_Code_Row;

   type Link_Kind_Row is record
      Kind     : U32;
      Standing : U32;
      Name     : Span;
   end record with
     Convention => C;

   for Link_Kind_Row use record
      Kind     at 0 range 0 .. 31;
      Standing at 4 range 0 .. 31;
      Name     at 8 range 0 .. 63;
   end record;

   type Link_Kind_Row_Array is array (Index range <>) of Link_Kind_Row;

   type Named_Code_Row is record
      Code     : U32;
      Standing : U32;
      Name     : Span;
   end record with
     Convention => C;

   for Named_Code_Row use record
      Code     at 0 range 0 .. 31;
      Standing at 4 range 0 .. 31;
      Name     at 8 range 0 .. 63;
   end record;

   type Named_Code_Row_Array is array (Index range <>) of Named_Code_Row;

   type Primitive_Row is record
      Id       : U32;
      Standing : U32;
      Name     : Span;
      Basis    : Span;
   end record with
     Convention => C;

   for Primitive_Row use record
      Id       at 0 range 0 .. 31;
      Standing at 4 range 0 .. 31;
      Name     at 8 range 0 .. 63;
      Basis    at 16 range 0 .. 63;
   end record;

   type Primitive_Row_Array is array (Index range <>) of Primitive_Row;

   type Primitive_Terminal_Row is record
      Id       : U32;
      Terminal : U16;
      By_Class : U16;
      Width    : I16;
      Height   : I16;
      Dx       : I16;
      Dy       : I16;
   end record with
     Convention => C;

   for Primitive_Terminal_Row use record
      Id       at 0 range 0 .. 31;
      Terminal at 4 range 0 .. 15;
      By_Class at 6 range 0 .. 15;
      Width    at 8 range 0 .. 15;
      Height   at 10 range 0 .. 15;
      Dx       at 12 range 0 .. 15;
      Dy       at 14 range 0 .. 15;
   end record;

   type Primitive_Terminal_Row_Array is array (Index range <>) of Primitive_Terminal_Row;

   type Rule_Info_Row is record
      Rule     : U16;
      Table    : U16;
      Reserved : U32;
      Name     : Span;
      Doc      : Span;
   end record with
     Convention => C;

   for Rule_Info_Row use record
      Rule     at 0 range 0 .. 15;
      Table    at 2 range 0 .. 15;
      Reserved at 4 range 0 .. 31;
      Name     at 8 range 0 .. 63;
      Doc      at 16 range 0 .. 63;
   end record;

   type Rule_Info_Row_Array is array (Index range <>) of Rule_Info_Row;

   type Enum_Value_Row is record
      Type_Of : Span;
      Name    : Span;
      Doc     : Span;
      Value   : U32;
      Is_Flag : U32;
   end record with
     Convention => C;

   for Enum_Value_Row use record
      Type_Of at 0 range 0 .. 63;
      Name    at 8 range 0 .. 63;
      Doc     at 16 range 0 .. 63;
      Value   at 24 range 0 .. 31;
      Is_Flag at 28 range 0 .. 31;
   end record;

   type Enum_Value_Row_Array is array (Index range <>) of Enum_Value_Row;

end Lw.Table_Rows;
