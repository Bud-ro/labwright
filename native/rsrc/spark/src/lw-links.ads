with Lw.Rows;          use Lw.Rows;
with Lw.Store;         use Lw.Store;
with Lw.Types;         use Lw.Types;
with Lw.Type_Write;    use Lw.Type_Write;
with Lw.Declared_Read; use Lw.Declared_Read;

package Lw.Links with
  Always_Terminates
is

   Tag_Livi : constant U32 := 16#4c49_7669#;
   Tag_Libd : constant U32 := 16#4c49_6264#;
   Tag_Lifp : constant U32 := 16#4c49_6670#;
   Tag_Lids : constant U32 := 16#4c49_6473#;

   function Is_Link (Tag : U32) return Boolean is
     (Tag = Tag_Livi or else Tag = Tag_Libd or else Tag = Tag_Lifp or else Tag = Tag_Lids);

   type Outcome is (Undecoded, Decoded, No_Room);

   type Slot is
     (Basic_Name, Basic_Path, Path_Empty_Tail, Basic_Tail, Two_Word, Vi_Reference_Flag, Vi_Reference, Typed_Tail,
      Offsets, Legacy_Offsets, Heap_Path, Sub_Vi_Name, Flag, Fixed_Skip, Name_Slot, Path_Slot, Boolean_Slot,
      String_Slot, Count_Slot, Api_Cache_Head, Api_Cache, Heap_Api_Offsets, File_Tail, Assembly_Path, Assembly_Name,
      Function_Name, Type_Descriptor, Top_Index, Member_Owners, Member_Length, Member_Tag, Member_Name, Guid);

   procedure Decode
     (Pool       : Byte_Array;
      Lo         : Big;
      Len        : Big;
      Section    : U32;
      Known      : Boolean;
      Version    : U32;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      F          : in out Fill;
      Deviations : in out Deviation_Array;
      Dev_Count  : in out Big;
      Row        : out Big;
      Stop_At    : out Big;
      Result     : out Outcome)
   with
     Pre  => Pool'First = 0 and then Store'First = 0 and then Deviations'First = 0 and then Pool'Length <= U32_Last
       and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F) and then Dev_Count in 0 .. Deviations'Length,
     Post => Fits_Out (Words, Texts, F)
       and then Dev_Count in 0 .. Deviations'Length;

   procedure Encode
     (Row        : Big;
      Pool       : Byte_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Store      : Byte_Array;
      Where      : Region_Map;
      Deviations : Deviation_Array;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Deviations'First = 0
       and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording;

end Lw.Links;
