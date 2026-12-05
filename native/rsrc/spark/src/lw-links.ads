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

   procedure Decode
     (Pool       : Bytes;
      Lo         : Big;
      Len        : Big;
      Section    : U32;
      Known      : Boolean;
      Version    : U32;
      Words      : in out Word_Table;
      Texts      : in out Text_Table;
      Store      : in out Bytes;
      Where      : in out Lw.Words;
      F          : in out Fill;
      Deviations : in out Deviation_Table;
      Dev_Count  : in out Big;
      Row        : out Big;
      Stop_At    : out Big;
      Result     : out Outcome)
   with
     Pre  => Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, Store, Where, F) and then Dev_Count in 0 .. Deviations'Length,
     Post => Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
       and then Dev_Count in 0 .. Deviations'Length;

   procedure Encode
     (Row        : Big;
      Pool       : Bytes;
      Words      : Word_Table;
      Texts      : Text_Table;
      Store      : Bytes;
      Where      : Lw.Words;
      Deviations : Deviation_Table;
      Base       : Big;
      Target     : in out Bytes;
      Marks      : in out Extent_Table;
      S          : in out Sink)
   with
     Pre  => Sound (S, Marks) and then Laid_Out (Store'Length, Where),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording;

end Lw.Links;
