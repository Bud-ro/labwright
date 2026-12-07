with Lw.Rows;           use Lw.Rows;
with Lw.Table_Rows;     use Lw.Table_Rows;
with Lw.Graph_Work;     use Lw.Graph_Work;
with Lw.Structure_Work; use Lw.Structure_Work;

package Lw.Structures with
  Pure,
  Always_Terminates
is

   type Structure_Counts is record
      Structures : Length;
      Frames     : Length;
      Ranges     : Length;
      Failed     : Boolean;
   end record;

   function Fits
     (N          : Structure_Counts;
      Structures : Structure_Row_Array;
      Frames     : Frame_Row_Array;
      Ranges     : Case_Range_Row_Array) return Boolean
   is (Structures'First = 0 and then Frames'First = 0 and then Ranges'First = 0
       and then N.Structures <= Structures'Length and then N.Frames <= Frames'Length
       and then N.Ranges <= Ranges'Length);

   procedure Build
     (Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Frame_List : in out U32_Array;
      Sel        : in out Selector_Array;
      Strings    : in out Pool_String_Array;
      Frame_Of   : out U32_Array;
      Structures : in out Structure_Row_Array;
      Frames     : in out Frame_Row_Array;
      Ranges     : in out Case_Range_Row_Array;
      N          : out Structure_Counts)
   with
     Pre  => Records'First = 0 and then Pool'First = 0 and then Frame_List'First = 0 and then Objects'First = 0
       and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Frame_Of'First = 0 and then Frame_Of'Length = Objects'Length and then Sel'First = 0
         and then Strings'First = 0
       and then Structures'First = 0 and then Frames'First = 0 and then Ranges'First = 0,
     Post => Fits (N, Structures, Frames, Ranges);

   procedure Kind_Of (Class : U16; Known : out Boolean; Kind : out Structure_Kind);

end Lw.Structures;
