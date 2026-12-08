with Lw.Rows;       use Lw.Rows;
with Lw.Store;      use Lw.Store;
with Lw.Types;      use Lw.Types;
with Lw.Type_Write; use Lw.Type_Write;

package Lw.Icon_Edits with
  Always_Terminates
is

   procedure Frame
     (Data       : Byte_Array;
      Base       : Length;
      From       : Big;
      To         : Big;
      Words      : in out Word_Array;
      Word_Count : in out Length;
      Texts      : in out Text_Array;
      Text_Count : in out Length;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Row        : out Big;
      Framed     : out Boolean;
      Room       : out Boolean)
   with
     Pre  => Data'First = 0 and then Words'First = 0 and then Texts'First = 0 and then From in 0 .. To
       and then To <= Data'Length and then Data'Length <= U32_Last - Base and then Word_Count <= Words'Length
       and then Text_Count <= Texts'Length,
     Post => Word_Count <= Words'Length and then Text_Count <= Texts'Length and then Row in 0 .. U32_Last;

   procedure Encode
     (Row    : Big;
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

end Lw.Icon_Edits;
