with Lw.Rows;             use Lw.Rows;
with Lw.Store;            use Lw.Store;
with Lw.Types;            use Lw.Types;
with Lw.Type_Write;       use Lw.Type_Write;
with Lw.Declared_Layouts; use Lw.Declared_Layouts;

package Lw.Declared_Write with
  Pure,
  Always_Terminates
is

      procedure Put_Int (Target : in out Byte_Array; S : in out Sink; C : Coding; Value : U32) with
     Pre  => S.Pos in 0 .. Pos_Cap,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Recording = S'Old.Recording
       and then S.Writing = S'Old.Writing;

   procedure Put_Zeros (Target : in out Byte_Array; S : in out Sink; N : Big) with
     Pre  => S.Pos in 0 .. Pos_Cap,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Recording = S'Old.Recording
       and then S.Writing = S'Old.Writing;

   procedure Patch_Tail (Target : in out Byte_Array; S : Sink; Tail : Big; C : Coding) with
     Pre => S.Pos in 0 .. Pos_Cap and then Tail >= -1;

   function Row_Image_Of
     (Child : Table_Id; Row : Big; Words : Word_Array; Texts : Text_Array; Store : Byte_Array; Where : Region_Map)
      return Row_Image with
     Pre => Words'First = 0 and then Texts'First = 0;

   function Has_Row (Child : Table_Id; Row : Big; Words : Word_Array; Texts : Text_Array; Where : Region_Map) return Boolean
   is
     (Words'First = 0 and then Texts'First = 0 and then Row >= 0
      and then (case Child is
                  when T_Word => Row < Words'Length,
                  when T_Text => Row < Texts'Length,
                  when Stored => Row < Count (Where, Child),
                  when others => False));

   procedure Mark_Slot
     (Marks : in out Extent_Array; S : in out Sink; Base : Big; T : Table_Id; Slot : Natural; Row : Big; Start : Big)
   with
     Pre  => Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Pos = S'Old.Pos and then S.Writing = S'Old.Writing
       and then S.Recording = S'Old.Recording;

   procedure Write
     (L      : Layout;
      T      : Table_Id;
      Row    : Big;
      Image  : Row_Image;
      Pool   : Byte_Array;
      Words  : Word_Array;
      Texts  : Text_Array;
      Store  : Byte_Array;
      Where  : Region_Map;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording;

   procedure Element
     (L      : Layout;
      Child  : Table_Id;
      Row    : Big;
      Pool   : Byte_Array;
      Words  : Word_Array;
      Texts  : Text_Array;
      Store  : Byte_Array;
      Where  : Region_Map;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording;

end Lw.Declared_Write;
