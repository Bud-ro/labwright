
package body Lw.Build is

   procedure Add_Bytes
     (Pool     : in out Byte_Array;
      Pool_Len : in out Length;
      Source   : Byte_Array;
      From     : Big;
      Count    : Big;
      Result   : out Span;
      State    : in out Status)
   is
   begin
      Result := Empty;
      if State /= Ok then
         return;
      end if;
      if Count > U32_Last - Pool_Len then
         State := Too_Large;
         return;
      end if;
      if Count > Pool'Length - Pool_Len then
         State := No_Room;
         return;
      end if;
      Octets.Copy (Source, From, Pool, Pool_Len, Count);
      Result := (First => U32 (Pool_Len), Len => U32 (Count));
      Pool_Len := Pool_Len + Count;
   end Add_Bytes;

   procedure Deviate
     (Deviations      : in out Deviation_Array;
      Deviation_Count : in out Length;
      Pool            : in out Byte_Array;
      Pool_Len        : in out Length;
      Broken          : Deviation_Rule;
      Row             : U32;
      Source          : Byte_Array;
      From            : Big;
      Count           : Big;
      State           : in out Status)
   is
      Held : Span;
   begin
      Add_Bytes (Pool, Pool_Len, Source, From, Count, Held, State);
      if State /= Ok then
         return;
      end if;
      if Deviation_Count >= Deviations'Length then
         State := No_Room;
         return;
      end if;
      Deviations (Deviation_Count) :=
        (Rule => Code (Broken), Table => Code (Target (Broken)), Row => Row, Content => Held);
      Deviation_Count := Deviation_Count + 1;
   end Deviate;

end Lw.Build;
